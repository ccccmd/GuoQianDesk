import CryptoKit
import Foundation

/// 单机本地数据一键拓扑合并上云服务。
/// - 按 `kind` 自动对齐四果默认清单（糖葫芦 / 网球 / 面包 / 柠檬）；
/// - 按名称对齐或自动远端补建自建颜色清单；
/// - 将单机未合并的顶层任务与子任务按父子拓扑顺序构建带确定性 `mutation_id` 的离线变更批次（≤ 80 条/批），推送到 `/api/v1/sync/push`；
/// - 已合并或远端同名已存在的父任务保留 `localParentID -> remoteTaskID` 映射，确保后续新增子任务准确挂入原父任务；
/// - 仅对服务端确认 `ok == true` 的条目记录合并指纹，避免校验失败项被误标记跳过。
public enum CloudMergeService {
    public struct MergeReport: Equatable, Sendable {
        public let createdLists: Int
        public let pushedTasks: Int
        public let skippedAlreadyMerged: Int
        public let failedCount: Int
        public let firstError: String?

        public init(
            createdLists: Int,
            pushedTasks: Int,
            skippedAlreadyMerged: Int,
            failedCount: Int = 0,
            firstError: String? = nil
        ) {
            self.createdLists = createdLists
            self.pushedTasks = pushedTasks
            self.skippedAlreadyMerged = skippedAlreadyMerged
            self.failedCount = failedCount
            self.firstError = firstError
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

        // 2. 拓扑排序：顶层任务在前，子任务在后；建立远端同名签名 -> 远端实体 ID 映射
        var remoteTopSigToID: [String: Int] = [:]
        for r in remoteBaseline.tasks where r.parent_id == nil {
            let sig = "\(r.title)|\(r.list?.kind.rawValue ?? "none")|\(r.due_at ?? "")|\(r.plan_at ?? "")"
            if remoteTopSigToID[sig] == nil {
                remoteTopSigToID[sig] = r.id
            }
        }

        // 顶层任务按 `prev_id` 前驱优先做无环拓扑排序，子任务紧随全部顶层任务之后
        let topLevelByID = Dictionary(uniqueKeysWithValues: localTasks.filter { $0.parent_id == nil }.map { ($0.id, $0) })
        var orderedTop: [TaskItem] = []
        var emittedTop = Set<Int>()
        var visitingTop = Set<Int>()
        func emitTopTask(_ t: TaskItem) {
            if emittedTop.contains(t.id) { return }
            if visitingTop.contains(t.id) { return } // 防环护栏
            visitingTop.insert(t.id)
            if let prev = t.prev_id, let pred = topLevelByID[prev] {
                emitTopTask(pred)
            }
            visitingTop.remove(t.id)
            emittedTop.insert(t.id)
            orderedTop.append(t)
        }
        for topTask in localTasks.filter({ $0.parent_id == nil }).sorted(by: { $0.id < $1.id }) {
            emitTopTask(topTask)
        }
        let childTasks = localTasks.filter { $0.parent_id != nil }.sorted { $0.id < $1.id }
        let orderedLocal = orderedTop + childTasks

        var mutations: [MutationItem] = []
        var verifiedFingerprints: [(fingerprint: String, remoteEntityID: Int?)] = []
        var mutIDToTaskInfo: [String: (localID: Int, tempID: String, fingerprint: String)] = [:]
        var localIDToTempID: [Int: String] = [:]
        var localParentToRemoteID: [Int: Int] = [:]
        var skipped = 0

        for task in orderedLocal {
            let fpSource = "acct:\(session.origin):\(session.user.id):localtask:\(task.id):\(task.title)"
            let fp = sha256Hex(fpSource)
            let sig = "\(task.title)|\(task.list?.kind.rawValue ?? "none")|\(task.due_at ?? "")|\(task.plan_at ?? "")"

            let fpRecord = standaloneRepo.mergedRemoteID(forFingerprint: fp)
            if fpRecord.exists {
                if let rid = fpRecord.remoteID {
                    localParentToRemoteID[task.id] = rid
                } else if task.parent_id == nil, let rid = remoteTopSigToID[sig] {
                    localParentToRemoteID[task.id] = rid
                    verifiedFingerprints.append((fingerprint: fp, remoteEntityID: rid))
                }
                skipped += 1
                continue
            }

            if task.parent_id == nil, let existingRemoteID = remoteTopSigToID[sig] {
                localParentToRemoteID[task.id] = existingRemoteID
                verifiedFingerprints.append((fingerprint: fp, remoteEntityID: existingRemoteID))
                skipped += 1
                continue
            }

            let tempID = "merge_\(session.user.id)_\(task.id)"
            localIDToTempID[task.id] = tempID

            var payload: [String: JSONValue] = [
                "title": .string(task.title),
                "priority": .int(task.priority),
                "bucket": .string((task.recur != nil || task.due_at != nil || task.plan_at != nil) ? TaskBucket.active.rawValue : task.bucket.rawValue)
            ]
            if !task.notes.isEmpty {
                payload["notes"] = .string(task.notes)
            }
            if let lid = task.list_id, let mappedLid = listIDMap[lid] {
                payload["list_id"] = .int(mappedLid)
            }
            if let pid = task.parent_id {
                if let parentTemp = localIDToTempID[pid] {
                    payload["parent_id"] = .string(parentTemp)
                } else if let remotePID = localParentToRemoteID[pid] {
                    payload["parent_id"] = .int(remotePID)
                }
            }
            if task.parent_id == nil, let prev = task.prev_id {
                if let remotePrev = localParentToRemoteID[prev] {
                    payload["prev_id"] = .int(remotePrev)
                } else if let prevTemp = localIDToTempID[prev] {
                    payload["prev_id"] = .string(prevTemp)
                }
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
            if let remOff = task.remind_offset_min {
                payload["remind_offset_min"] = .int(remOff)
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
            mutIDToTaskInfo[createMutID] = (localID: task.id, tempID: tempID, fingerprint: fp)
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
        }

        // 3. 分批推送（单批上限 80 条，严守服务端 ≤ 100 条约束，跨批传递 id_map，并仅对 `ok == true` 项记录指纹）
        var crossBatchIDMap: [String: Int] = [:]
        var pushedTaskCount = 0
        var failedCount = 0
        var firstError: String?
        let batchSize = 80
        var idx = 0
        while idx < mutations.count {
            let end = min(mutations.count, idx + batchSize)
            let slice = mutations[idx..<end].map { $0.rewritten(with: crossBatchIDMap) }
            let resp = try await apiClient.syncPush(session: session, mutations: Array(slice))
            for (k, v) in resp.id_map {
                crossBatchIDMap[k] = v
            }
            for res in resp.results where res.mutation_id.hasPrefix("m_create_") {
                if res.ok {
                    pushedTaskCount += 1
                    if let info = mutIDToTaskInfo[res.mutation_id] {
                        let remoteID = res.entity_id ?? crossBatchIDMap[info.tempID]
                        if let rid = remoteID {
                            localParentToRemoteID[info.localID] = rid
                        }
                        verifiedFingerprints.append((fingerprint: info.fingerprint, remoteEntityID: remoteID))
                    }
                } else {
                    failedCount += 1
                    if firstError == nil {
                        firstError = res.error ?? "合并校验未通过（HTTP \(res.status)）"
                    }
                }
            }
            idx = end
        }

        if !verifiedFingerprints.isEmpty {
            try standaloneRepo.markMergedFingerprints(verifiedFingerprints)
        }

        return MergeReport(
            createdLists: createdListsCount,
            pushedTasks: pushedTaskCount,
            skippedAlreadyMerged: skipped,
            failedCount: failedCount,
            firstError: firstError
        )
    }

    private static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
