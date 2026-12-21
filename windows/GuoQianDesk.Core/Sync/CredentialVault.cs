using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using GuoQianDesk.Core.Models;

namespace GuoQianDesk.Core.Sync
{
    /// <summary>
    /// Windows 原生 DPAPI 账号级加密凭据保险库（对标 macOS Keychain，加密存储联机 JWT 与服务地址）。
    /// </summary>
    public static class CredentialVault
    {
        private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("com.ccccmd.guoqiandesk.dpapi.v1");

        private static string GetVaultPath(string? customRoot)
        {
            var root = customRoot ?? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "GuoQianDesk");
            Directory.CreateDirectory(root);
            return Path.Combine(root, "session.vault");
        }

        public static void SaveSession(AuthSession session, string? customRoot = null)
        {
            var path = GetVaultPath(customRoot);
            var jsonBytes = JsonSerializer.SerializeToUtf8Bytes(session);
            byte[] storedBytes;
            if (OperatingSystem.IsWindows())
            {
                storedBytes = ProtectedData.Protect(jsonBytes, Entropy, DataProtectionScope.CurrentUser);
            }
            else
            {
                storedBytes = jsonBytes;
            }
            File.WriteAllBytes(path, storedBytes);
        }

        public static AuthSession? LoadSession(string? customRoot = null)
        {
            var path = GetVaultPath(customRoot);
            if (!File.Exists(path)) return null;
            try
            {
                var raw = File.ReadAllBytes(path);
                byte[] plain = OperatingSystem.IsWindows()
                    ? ProtectedData.Unprotect(raw, Entropy, DataProtectionScope.CurrentUser)
                    : raw;
                return JsonSerializer.Deserialize<AuthSession>(plain);
            }
            catch
            {
                return null;
            }
        }

        public static void DeleteSession(string? customRoot = null)
        {
            var path = GetVaultPath(customRoot);
            try { if (File.Exists(path)) File.Delete(path); } catch { }
        }

        // MARK: - 单机「灵犀 AI」大模型 API Key DPAPI 当前用户级加密存取（绝不明文写入 preferences.json）

        private static string GetAiKeyVaultPath(string? customRoot)
        {
            var root = customRoot ?? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "GuoQianDesk");
            Directory.CreateDirectory(root);
            return Path.Combine(root, "lingxi_ai.vault");
        }

        public static void SaveAiApiKey(string? apiKey, string? customRoot = null)
        {
            var path = GetAiKeyVaultPath(customRoot);
            var trimmed = (apiKey ?? "").Trim();
            if (string.IsNullOrEmpty(trimmed))
            {
                DeleteAiApiKey(customRoot);
                return;
            }
            var plainBytes = Encoding.UTF8.GetBytes(trimmed);
            byte[] stored = OperatingSystem.IsWindows()
                ? ProtectedData.Protect(plainBytes, Entropy, DataProtectionScope.CurrentUser)
                : plainBytes;
            File.WriteAllBytes(path, stored);
        }

        public static string? LoadAiApiKey(string? customRoot = null)
        {
            var path = GetAiKeyVaultPath(customRoot);
            if (!File.Exists(path)) return null;
            try
            {
                var raw = File.ReadAllBytes(path);
                byte[] plain = OperatingSystem.IsWindows()
                    ? ProtectedData.Unprotect(raw, Entropy, DataProtectionScope.CurrentUser)
                    : raw;
                var text = Encoding.UTF8.GetString(plain).Trim();
                return string.IsNullOrEmpty(text) ? null : text;
            }
            catch
            {
                return null;
            }
        }

        public static void DeleteAiApiKey(string? customRoot = null)
        {
            var path = GetAiKeyVaultPath(customRoot);
            try { if (File.Exists(path)) File.Delete(path); } catch { }
        }
    }
}
