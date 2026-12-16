import CryptoKit
import Foundation

/// 单机本地数据一键拓扑合并上云服务。
/// - 按 `kind` 自动对齐四果默认清单（糖葫芦 / 网球 / 面包 / 柠檬）；
/// - 按名称对齐或自动远端补建自建颜色清单；
/// - 将单机未合并的顶层任务与子任务按父子拓扑顺序构建带确定性 `mutation_id` 的离线变更批次（≤ 80 条/批），推送到 `/api/v1/sync/push`；
/// - 本地记录合并指纹，重复点击不会制造双份任务。
public enum CloudMergeService {
    public struct MergeReport: Equatable, Sendable {
        public let createdLists: Int
        public let pushedTasks: Int
        public let skippedAlreadyMerged: Int

        public init(createdLists: Int, pushedTasks: Int, skippedAlreadyMerged: Int) {
            self.createdLists = createdLists
            self.pushedTasks = pushedTasks
            self.skippedAlreadyMerged = skippedAlreadyMerged
        }
    }

    public static func mergeStandaloneIntoCloud(
        standaloneRepo: LocalTaskRepository,
        apiClient: GuoQianAPIClient,
        session: AuthSession
    ) async throws -> MergeReport {
        let tz = TimeZoneHelper.resolve(session.user.timezone)
        let today = TimeZoneHelper.todayKey(in: tz)

        let localLists = try standaloneRepo.fetchLists(todayYMD: today, in: tz)
        let localTasks = try standaloneRepo.fetchAllActiveTasks()

        let remoteBaseline = try await apiClient.fetchBaseline(session: session)
        var remoteLists = remoteBaseline.lists

        // 1. 建立本地 list_id -> 远端 list_id 映射
        var listIDMap: [Int: Int] = [:]
        var createdListsCount = 0

        for lList in localLists {
            if lList.kind != .custom && lList.kind != .none {
                if let match = remoteLists.first(where: { $0.kind == lList.kind }) {
                    listIDMap[lList.id] = match.id
                }
            } else if lList.kind == .custom {
                if let match = remoteLists.first(where: { $0.kind == .custom && $0.name == lList.name }) {
                    listIDMap[lList.id] = match.id
                } else {
                    let created = try await apiClient.createList(session: session, name: lList.name, color: lList.color)
                    remoteLists.append(created)
                    listIDMap[lList.id] = created.id
                    createdListsCount += 1
                }
            }
        }

        // 2. 拓扑排序：顶层任务在前，子任务在后；跳过已合并指纹或远端同名同日已存在项
        let remoteSignatures = Set(remoteBaseline.tasks.map { r in
            "\(r.title)|\(r.list?.kind.rawValue ?? "none")|\(r.due_at ?? "")|\(r.plan_at ?? "")"
        })

        let orderedLocal = localTasks.sorted { a, b in
            let aIsChild = a.parent_id != nil
            let bIsChild = b.parent_id != nil
            if aIsChild != bIsChild { return !aIsChild }
            return a.id < b.id
        }

        var mutations: [MutationItem] = []
        var pendingFingerprints: [String] = []
        var localIDToTempID: [Int: String] = [:]
        var skipped = 0

        for task in orderedLocal {
            let fpSource = "acct:\(session.origin):\(session.user.id):localtask:\(task.id):\(task.title)"
            let fp = sha256Hex(fpSource)
            let sig = "\(task.title)|\(task.list?.kind.rawValue ?? "none")|\(task.due_at ?? "")|\(task.plan_at ?? "")"

            if standaloneRepo.hasMergedFingerprint(fp) || (task.parent_id == nil && remoteSignatures.contains(sig)) {
                skipped += 1
                continue
            }

            let tempID = "merge_\(session.user.id)_\(task.id)"
            localIDToTempID[task.id] = tempID

            var payload: [String: JSONValue] = [
                "title": .string(task.title),
                "priority": .int(task.priority),
                "bucket": .string(task.bucket.rawValue)
            ]
            if !task.notes.isEmpty {
                payload["notes"] = .string(task.notes)
            }
            if let lid = task.list_id, let mappedLid = listIDMap[lid] {
                payload["list_id"] = .int(mappedLid)
            }
            if let pid = task.parent_id, let parentTemp = localIDToTempID[pid] {
                payload["parent_id"] = .string(parentTemp)
            }
            if let due = task.due_at {
                payload["due_at"] = .string(due)
            }
            if let plan = task.plan_at {
                payload["plan_at"] = .string(plan)
            }
            if let rem = task.reminder_at {
                payload["reminder_at"] = .string(rem)
            }
            if let dur = task.duration_min {
                payload["duration_min"] = .int(dur)
            }
            if var recur = task.recur {
                recur.anchor = nil // 客户端创建不传服务端内部 anchor 字段
                payload["recur"] = JSONValue.encodeModel(recur)
            }
            if !task.tags.isEmpty {
                payload["tag_names"] = .array(task.tags.map { .string($0.name) })
            }

            let createMutID = "m_create_\(fp.prefix(24))"
            mutations.append(MutationItem(
                mutation_id: createMutID,
                op: .taskCreate,
                temp_id: tempID,
                payload: payload
            ))

            if task.status == .done && task.recur == nil {
                let doneMutID = "m_done_\(fp.prefix(24))"
                mutations.append(MutationItem(
                    mutation_id: doneMutID,
                    op: .taskComplete,
                    target_id: .temp(tempID),
                    payload: [:]
                ))
            }

            pendingFingerprints.append(fp)
        }

        // 3. 分批推送（单批上限 80 条，严守服务端 ≤ 100 条约束，并跨批传递 id_map）
        var crossBatchIDMap: [String: Int] = [:]
        var pushedTaskCount = 0
        let batchSize = 80
        var idx = 0
        while idx < mutations.count {
            let end = min(mutations.count, idx + batchSize)
            let slice = mutations[idx..<end].map { $0.rewritten(with: crossBatchIDMap) }
            let resp = try await apiClient.syncPush(session: session, mutations: Array(slice))
            for (k, v) in resp.id_map {
                crossBatchIDMap[k] = v
            }
            let createdOK = resp.results.filter { $0.ok && $0.mutation_id.hasPrefix("m_create_") }.count
            pushedTaskCount += createdOK
            idx = end
        }

        if !pendingFingerprints.isEmpty {
            try standaloneRepo.markMergedFingerprints(pendingFingerprints)
        }

        return MergeReport(
            createdLists: createdListsCount,
            pushedTasks: pushedTaskCount,
            skippedAlreadyMerged: skipped
        )
    }

    private static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
