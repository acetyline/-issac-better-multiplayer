using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Xml;
using System.Xml.Linq;

namespace BetterMultiplayer
{
    public sealed class ModProfile
    {
        public bool Enabled;
        public List<ModEntry> Mods = new List<ModEntry>();
    }

    public sealed class ModEntry
    {
        public string Id, Folder, Version;
        [ScriptIgnore] public string Name;
        public SortedDictionary<string, string> Settings = new SortedDictionary<string, string>(StringComparer.Ordinal);
    }

    internal sealed class ModSync
    {
        private const int MaxManifest = 48 * 1024;
        private const int MaxSettings = 64 * 1024;
        private const int MaxSlotSettings = 4096;
        private const string MenuId = "2494192799";
        private const string MenuKey = "ModConfigSave";
        private const string GoodTripPlusId = "3813175350";
        private const string MinimapId = "1978904635";
        private const string IncompleteMap = "incomplete-minimapi";
        private const string DesyncGuardId = "3760197742";
        private const string TimeMachineId = "2617557401";
        private const string TimeMachineFixedId = "3169946719";
        private static readonly HashSet<string> FullSlotSyncIds = new HashSet<string>(StringComparer.Ordinal)
        {
            TimeMachineFixedId,
            "3033566163", // Range fix for Bones & Sword
        };
        private static readonly HashSet<string> KnownClientOnlyIds = new HashSet<string>(StringComparer.Ordinal)
        {
            "3844818566", // Better Multiplayer companion
            "3568677664", // CN Patch for Rep+
            "3630337418", // RGON CN Patch for Rep+
        };
        private static readonly string[] ConfigFiles = { "config.json", "settings.json", "options.json" };
        private static readonly string[] Slots = { "save1.dat", "save2.dat", "save3.dat" };
        private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
        private static readonly Regex GoodTripName = new Regex(@"good[\s_-]*trip", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        private static readonly Regex GoodTripPlusName = new Regex(@"good[\s_-]*trip[\s_-]*plus", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        private static readonly Regex DesyncGuardName = new Regex(@"desync[\s_-]*guard", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        private static readonly Regex DisplayWhitespace = new Regex(@"[\p{Cc}\p{Cf}\s]+");

        private static bool IsBlockedMod(string id, string name, string folder)
        {
            if (id == "3127536138" || String.Equals(folder, "repentogon_3127536138", StringComparison.OrdinalIgnoreCase) ||
                id == "1630477831" || id == DesyncGuardId ||
                (!String.IsNullOrEmpty(name) && DesyncGuardName.IsMatch(name)) ||
                (!String.IsNullOrEmpty(folder) && DesyncGuardName.IsMatch(folder)))
                return true;
            if (id == GoodTripPlusId ||
                (!String.IsNullOrEmpty(name) && GoodTripPlusName.IsMatch(name)) ||
                (!String.IsNullOrEmpty(folder) && GoodTripPlusName.IsMatch(folder)))
                return false;
            return (!String.IsNullOrEmpty(name) && GoodTripName.IsMatch(name)) ||
                   (!String.IsNullOrEmpty(folder) && GoodTripName.IsMatch(folder));
        }
        private readonly string mods, data, session;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = MaxSettings, RecursionLimit = 32 };

        private sealed class Installed
        {
            internal ModEntry Entry;
            internal string Path;
            internal bool ClientOnly;
        }

        private readonly HashSet<string> userClientOnly = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        private ModSync(string game, string session)
        {
            mods = Path.Combine(game, "mods");
            data = Path.Combine(game, "data");
            this.session = session;
            LoadUserClientOnlyList();
        }

        private void LoadUserClientOnlyList()
        {
            string listFile = Path.Combine(mods, "bettermultiplayer-client-only.txt");
            if (!File.Exists(listFile) || !Plain(listFile))
                return;
            try
            {
                foreach (string raw in File.ReadAllLines(listFile, Utf8))
                {
                    string line = raw.Trim();
                    if (line.Length > 0 && !line.StartsWith("#", StringComparison.Ordinal))
                        userClientOnly.Add(line);
                }
            }
            catch { }
        }

        private bool IsClientOnlyMod(string path, ModEntry entry)
        {
            if (entry.Id == TimeMachineId || FullSlotSyncIds.Contains(entry.Id) ||
                entry.Id == GoodTripPlusId || entry.Id == MinimapId || entry.Id == MenuId)
                return false;
            if (KnownClientOnlyIds.Contains(entry.Id) || userClientOnly.Contains(entry.Id) ||
                userClientOnly.Contains(entry.Folder) || userClientOnly.Contains(Path.GetFileName(path)))
                return true;

            // Treat only resource packs with a known visual/audio file set as local.
            var pending = new Stack<string>();
            pending.Push(path);
            while (pending.Count > 0)
            {
                string dir = pending.Pop();
                foreach (string child in Directory.EnumerateFileSystemEntries(dir))
                {
                    if (!Plain(child)) return false;
                    if (Directory.Exists(child)) { pending.Push(child); continue; }
                    string name = Path.GetFileName(child).ToLowerInvariant();
                    if (dir == path && (name == "metadata.xml" || name == "disable.it")) continue;
                    switch (Path.GetExtension(name))
                    {
                        case ".png": case ".jpg": case ".ogg": case ".wav": case ".fnt":
                        case ".md": case ".txt": break;
                        default: return false;
                    }
                }
            }
            return true;
        }

        private static IEnumerable<Installed> EnabledMods(List<Installed> installed, List<string> blocked)
        {
            var enabled = installed.Where(item => !item.ClientOnly &&
                !File.Exists(Path.Combine(item.Path, "disable.it"))).ToList();
            if (enabled.Any(item => item.Entry.Id == TimeMachineFixedId))
            {
                foreach (var old in enabled.Where(item => item.Entry.Id == TimeMachineId))
                    blocked.Add(Path.GetFileName(old.Path));
                enabled.RemoveAll(item => item.Entry.Id == TimeMachineId);
            }
            return enabled.OrderBy(item => item.Entry.Id, StringComparer.Ordinal);
        }

        private static int Main(string[] args)
        {
            Console.OutputEncoding = Utf8;
            try
            {
                if (args.Length != 4)
                    throw new IOException("请从 Better Multiplayer 启动 Mod 同步。");
                var sync = new ModSync(args[1], args[2]);
                if (args[0] == "prepare")
                    sync.Prepare();
                else if (args[0] == "scan" && (args[3] == "0" || args[3] == "1"))
                    sync.Export(args[3] == "1");
                else if (args[0] == "plan")
                    sync.Plan(args[3]);
                else if (args[0] == "check")
                {
                    sync.Apply(true);
                    Publish(Path.Combine(sync.session, "check-ready.txt"), args[3], Utf8);
                }
                else if (args[0] == "apply")
                    Console.WriteLine(sync.Apply(false) ? "1" : "0");
                else
                    throw new IOException("请核对 Mod 同步操作。");
                return 0;
            }
            catch (Exception error)
            {
                Console.Error.WriteLine(error.Message);
                return 1;
            }
        }

        private List<Installed> InstalledMods(List<string> blocked = null)
        {
            RequirePlain(mods);
            var installed = new List<Installed>();
            if (Directory.Exists(mods))
            {
                foreach (string path in Directory.EnumerateDirectories(mods).Where(Plain))
                {
                    var mod = ReadMod(path, null, blocked);
                    if (mod != null)
                    {
                        mod.ClientOnly = IsClientOnlyMod(mod.Path, mod.Entry);
                        installed.Add(mod);
                    }
                }
            }
            return installed;
        }

        private static XElement ReadMetadata(string file)
        {
            var parser = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null, MaxCharactersInDocument = 1024 * 1024 };
            try
            {
                using (var input = File.OpenRead(file))
                {
                    // Workshop 0.6 used the utf8 alias. Decode that declaration with strict UTF-8.
                    byte[] prefix = new byte[512];
                    int count = input.Read(prefix, 0, prefix.Length);
                    int start = count >= 3 && prefix[0] == 0xef && prefix[1] == 0xbb && prefix[2] == 0xbf ? 3 : 0;
                    if (Regex.IsMatch(Encoding.ASCII.GetString(prefix, start, count - start),
                        @"\A<\?xml\s+[^?]*\bencoding\s*=\s*(['""])utf8\1", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                    {
                        input.Position = start;
                        using (var text = new StreamReader(input, Utf8, false))
                        using (var reader = XmlReader.Create(text, parser))
                            return XElement.Load(reader);
                    }
                    input.Position = 0;
                    using (var reader = XmlReader.Create(input, parser))
                        return XElement.Load(reader);
                }
            }
            catch (Exception error)
            {
                if (!(error is XmlException) && !(error is DecoderFallbackException)) throw;
                throw new IOException("请检查 Mod 元数据文件「" + file + "」。" +
                                      Environment.NewLine + error.Message, error);
            }
        }

        private static string MinimapVersion(string root, string version)
        {
            string scripts = Path.Combine(root, "scripts", "minimapapi");
            string ui = Path.Combine(root, "resources", "gfx", "ui");
            foreach (string file in new[] {Path.Combine(root, "main.lua"), Path.Combine(root, "scripts", "minimapapi.lua"),
                Path.Combine(scripts, "init.lua"), Path.Combine(scripts, "main.lua"), Path.Combine(scripts, "version.lua"),
                Path.Combine(scripts, "config.lua"), Path.Combine(scripts, "data.lua"), Path.Combine(scripts, "cache.lua"),
                Path.Combine(ui, "minimap1.anm2"), Path.Combine(ui, "minimap2.anm2")})
            {
                if (!File.Exists(file) || !Plain(file) || new FileInfo(file).Length == 0)
                    return IncompleteMap;
            }
            string init = Path.Combine(scripts, "init.lua");
            if (new FileInfo(init).Length > 65536) return IncompleteMap;
            foreach (Match require in Regex.Matches(File.ReadAllText(init),
                @"(?m)^\s*require\s*\(?\s*['""]scripts\.minimapapi\.([a-zA-Z0-9_]+)['""]"))
            {
                string module = Path.Combine(scripts, require.Groups[1].Value + ".lua");
                if (!File.Exists(module) || !Plain(module) || new FileInfo(module).Length == 0)
                    return IncompleteMap;
            }
            // Workshop metadata and the loaded Lua API can have distinct versions.
            string path = Path.Combine(scripts, "version.lua");
            if (new FileInfo(path).Length > 65536) return IncompleteMap;
            string code = File.ReadAllText(path);
            Match major = Regex.Match(code, @"(?m)^\s*MinimapAPI\.MajorVersion\s*=\s*([0-9]{1,6})\b");
            Match minor = Regex.Match(code, @"(?m)^\s*MinimapAPI\.MinorVersion\s*=\s*([0-9]{1,6})\b");
            return major.Success && minor.Success ? version + "+api." + major.Groups[1].Value + "." + minor.Groups[1].Value : version;
        }

        private static Installed ReadMod(string path, string workshop, List<string> blocked = null)
        {
            string actualFolder = Path.GetFileName(path);
            if (IsBlockedMod(workshop, null, actualFolder))
            {
                if (blocked != null) blocked.Add(actualFolder);
                return null;
            }
            string file = Path.Combine(path, "metadata.xml");
            if (!File.Exists(file) || !Plain(file))
                return null;
            var xml = ReadMetadata(file);
            if (xml.Name != "metadata")
                return null;

            string folder = ((string)xml.Element("directory") ?? actualFolder).Trim().ToLowerInvariant();
            string id = ((string)xml.Element("id") ?? "").Trim();
            var suffix = Regex.Match(actualFolder, @"_([0-9]{8,20})$");
            if (!WorkshopId(id) && suffix.Success && WorkshopId(suffix.Groups[1].Value))
                id = suffix.Groups[1].Value;
            string resolvedId = workshop ?? (WorkshopId(id) ? id : "local:" + folder);
            if (IsBlockedMod(resolvedId, (string)xml.Element("name"), folder))
            {
                if (blocked != null) blocked.Add(actualFolder);
                return null;
            }
            if (!SafeFolder(folder))
                throw new IOException("请核对 Mod 目录名「" + folder + "」。");
            string version = ((string)xml.Element("version") ?? "").Trim();
            if (resolvedId == MinimapId)
                version = MinimapVersion(path, version);
            if (version.Length > 120)
                throw new IOException("请核对 Mod 版本「" + folder + "」。");
            if (workshop != null && WorkshopId(id) && workshop != id)
                return null;
            return new Installed
            {
                Path = path,
                Entry = new ModEntry { Id = resolvedId,
                    Folder = folder, Version = version, Name = DisplayName((string)xml.Element("name"), folder) }
            };
        }

        private static string DisplayName(string value, string folder)
        {
            string name = DisplayWhitespace.Replace(value ?? "", " ").Trim();
            if (name.Length == 0) name = folder;
            if (name.Length > 100)
            {
                int end = Char.IsHighSurrogate(name[99]) ? 99 : 100;
                name = name.Substring(0, end).TrimEnd();
            }
            return name;
        }

        private void Prepare()
        {
            var blocked = new List<string>();
            var installed = InstalledMods(blocked);
            EnabledMods(installed, blocked);
            Publish(Path.Combine(session, "blocked-mods.txt"), String.Join("\n", blocked), Utf8);
            PublishInstalled(installed);
        }

        private void PublishInstalled(List<Installed> installed)
        {
            Publish(Path.Combine(session, "installed.txt"), String.Join(",", installed.Where(item =>
                item.Entry.Id != MinimapId || item.Entry.Version != IncompleteMap).Select(item => item.Entry.Id)
                .Where(WorkshopId).Distinct(StringComparer.Ordinal)), Utf8);
        }

        private void Export(bool enabled)
        {
            var blocked = new List<string>();
            var installed = InstalledMods(blocked);
            var profile = new ModProfile { Enabled = enabled };
            if (profile.Enabled)
            {
                foreach (var item in EnabledMods(installed, blocked))
                {
                    var mod = item.Entry;
                    if (profile.Mods.Any(previous => previous.Id == mod.Id || previous.Folder == mod.Folder))
                        throw new IOException("发现重复的启用 Mod「" + mod.Folder + "」。");
                    ReadSettings(mod);
                    profile.Mods.Add(mod);
                }
            }
            Publish(Path.Combine(session, "blocked-mods.txt"), String.Join("\n", blocked), Utf8);
            PublishInstalled(installed);
            Publish(Path.Combine(session, "local.txt"), Encode(profile), Utf8);
        }

        private void ReadSettings(ModEntry mod)
        {
            string folder = SettingsDirectory(mod);
            foreach (string name in ConfigFiles)
            {
                string file = Path.Combine(folder, name);
                if (File.Exists(file))
                    mod.Settings[name] = Canonical(ReadJson(file));
            }
            if (mod.Id == MenuId && mod.Folder == "mod_config_menu_cn")
            {
                foreach (string slot in Slots)
                {
                    var settings = ReadObject(Path.Combine(folder, slot));
                    object value;
                    if (!settings.TryGetValue(MenuKey, out value)) continue;
                    if (value is string && ((string)value).Length > 0)
                        value = json.DeserializeObject((string)value);
                    if (value is IDictionary<string, object>)
                        mod.Settings[slot] = Canonical(value);
                }
                return;
            }
            if (FullSlotSyncIds.Contains(mod.Id))
            {
                foreach (string slot in Slots)
                {
                    var settings = ReadObject(Path.Combine(folder, slot));
                    if (settings.Count > 0)
                        mod.Settings[slot] = SlotValue(mod, settings);
                }
            }
        }

        private string SlotValue(ModEntry mod, IDictionary<string, object> settings)
        {
            string value = Canonical(settings);
            if (Utf8.GetByteCount(value) > MaxSlotSettings)
                throw new IOException("请检查存档设置大小「" + mod.Folder + "」。");
            foreach (string key in new[] { "speedmax", "moddedmax", "speeda", "RangeFactor", "RangeFactorBOC" })
            {
                object raw;
                double number;
                if (settings.TryGetValue(key, out raw) && (raw is string ||
                    !Double.TryParse(Convert.ToString(raw, CultureInfo.InvariantCulture), NumberStyles.Float,
                        CultureInfo.InvariantCulture, out number) || Double.IsNaN(number) ||
                    number < 0 || number > (key == "speeda" ? 1 : key.StartsWith("Range") ? 100 : 10)))
                    throw new IOException("请检查 Mod 参数「" + mod.Folder + " / " + key + "」。");
            }
            return value;
        }

        private string Encode(ModProfile profile)
        {
            var workshop = profile.Mods.Where(mod => WorkshopId(mod.Id)).ToList();
            string wire = "BM2\n" + String.Join(",", workshop.Select(mod => mod.Id)) + "\n" +
                String.Join("\t", workshop.Select(mod => mod.Name)) + "\n" +
                Convert.ToBase64String(Utf8.GetBytes(json.Serialize(profile)));
            if (profile.Mods.Count > 256 || Utf8.GetByteCount(wire) > MaxManifest)
                throw new IOException("请精简本房的 Mod 设置后重新建房。");
            return wire;
        }

        private ModProfile Decode(string wire, bool localScan = false)
        {
            var lines = wire.Split('\n');
            if (Utf8.GetByteCount(wire) > MaxManifest || lines.Length != 4 || lines[0] != "BM2")
                throw new IOException("请与房主使用同一版好友联机安装包。");
            var profile = json.Deserialize<ModProfile>(Utf8.GetString(Convert.FromBase64String(lines[3])));
            if (profile == null || profile.Mods == null || profile.Mods.Count > 256 || !profile.Enabled && profile.Mods.Count > 0)
                throw new IOException("请房主重新创建好友房。");

            var ids = new HashSet<string>(StringComparer.Ordinal);
            var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string[] labels = lines[2].Split('\t');
            int label = 0;
            foreach (var mod in profile.Mods)
            {
                if (mod != null)
                    mod.Name = WorkshopId(mod.Id) && label < labels.Length ? labels[label++] : mod.Folder;
                if (mod == null || (!localScan && mod.Id == MinimapId && mod.Version == IncompleteMap) || KnownClientOnlyIds.Contains(mod.Id) || !SafeFolder(mod.Folder) || IsBlockedMod(mod.Id, mod.Name, mod.Folder) ||
                    mod.Version == null || mod.Version.Length > 120 || (WorkshopId(mod.Id) && mod.Name != DisplayName(mod.Name, mod.Folder)) ||
                    (!WorkshopId(mod.Id) && mod.Id != "local:" + mod.Folder) ||
                    !ids.Add(mod.Id) || !folders.Add(mod.Folder) || mod.Settings == null)
                    throw new IOException("请房主核对启用的 Mod 清单。");
                mod.Settings = new SortedDictionary<string, string>(mod.Settings, StringComparer.Ordinal);
                foreach (var file in mod.Settings)
                {
                    bool menu = mod.Id == MenuId && mod.Folder == "mod_config_menu_cn" && Slots.Contains(file.Key);
                    bool fullSlot = FullSlotSyncIds.Contains(mod.Id) && Slots.Contains(file.Key);
                    if ((!menu && !fullSlot && !ConfigFiles.Contains(file.Key)) ||
                        file.Value == null || file.Value.Length > MaxSettings)
                        throw new IOException("请房主核对 Mod 设置「" + mod.Folder + "」。");
                    object parsed = json.DeserializeObject(file.Value);
                    if (fullSlot && parsed is IDictionary<string, object>)
                        SlotValue(mod, (IDictionary<string, object>)parsed);
                    if (Canonical(parsed) != file.Value)
                        throw new IOException("请核对 Mod 配置格式「" + mod.Folder + "」。");
                    if ((menu || fullSlot) && !(parsed is IDictionary<string, object>))
                        throw new IOException("请房主核对 Mod 存档配置「" + mod.Folder + "」。");
                }
            }
            var workshop = profile.Mods.Where(mod => WorkshopId(mod.Id)).ToList();
            if ((ids.Contains(TimeMachineId) && ids.Contains(TimeMachineFixedId)) ||
                !profile.Mods.Select(m => m.Id).SequenceEqual(ids.OrderBy(id => id, StringComparer.Ordinal)) ||
                lines[1] != String.Join(",", workshop.Select(mod => mod.Id)) ||
                lines[2] != String.Join("\t", workshop.Select(mod => mod.Name)))
                throw new IOException("请房主刷新 Mod 清单后重新邀请。");
            return profile;
        }

        private static bool WorkshopId(string id)
        {
            ulong parsed;
            return UInt64.TryParse(id, NumberStyles.None, CultureInfo.InvariantCulture, out parsed) && parsed > 0 &&
                id == parsed.ToString(CultureInfo.InvariantCulture);
        }

        private static bool SafeFolder(string name)
        {
            return !String.IsNullOrWhiteSpace(name) && name.Length <= 150 && name != "." && name != ".." &&
                name.IndexOfAny(Path.GetInvalidFileNameChars()) < 0 && !name.EndsWith(".") && !name.EndsWith(" ") &&
                !Regex.IsMatch(name, @"^(?:CON|PRN|AUX|NUL|COM[0-9¹²³]|LPT[0-9¹²³])(?:\.|$)", RegexOptions.IgnoreCase);
        }

        private string SettingsDirectory(ModEntry mod)
        {
            RequirePlain(data);
            string folder = Path.Combine(data, mod.Folder);
            RequirePlain(folder);
            return folder;
        }

        private object ReadJson(string path)
        {
            RequirePlain(path);
            if (new FileInfo(path).Length > MaxSettings)
                throw new IOException("请核对 Mod 设置文件大小「" + Path.GetFileName(path) + "」。");
            return json.DeserializeObject(File.ReadAllText(path, Utf8));
        }

        private IDictionary<string, object> ReadObject(string path)
        {
            if (!File.Exists(path))
                return new Dictionary<string, object>(StringComparer.Ordinal);
            RequirePlain(path);
            if (new FileInfo(path).Length == 0)
                return new Dictionary<string, object>(StringComparer.Ordinal);
            var value = ReadJson(path) as IDictionary<string, object>;
            if (value == null)
                throw new IOException("请核对 Mod 存档格式「" + path + "」。");
            return value;
        }

        private string Canonical(object value)
        {
            var dictionary = value as IDictionary<string, object>;
            if (dictionary != null)
                return "{" + String.Join(",", dictionary.OrderBy(pair => pair.Key, StringComparer.Ordinal)
                    .Select(pair => json.Serialize(pair.Key) + ":" + Canonical(pair.Value))) + "}";
            var list = value as IList;
            return list == null ? json.Serialize(value) : "[" + String.Join(",", list.Cast<object>().Select(Canonical)) + "]";
        }

        private static bool Plain(string path)
        {
            return (File.GetAttributes(path) & FileAttributes.ReparsePoint) == 0;
        }

        private static void RequirePlain(string path)
        {
            if ((File.Exists(path) || Directory.Exists(path)) && !Plain(path))
                throw new IOException("请核对 Mod 文件路径「" + Path.GetFileName(path) + "」。");
        }

        private static void Publish(string path, string contents, Encoding encoding)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temporary = path + "." + Guid.NewGuid().ToString("N");
            try
            {
                File.WriteAllText(temporary, contents, encoding);
                if (File.Exists(path))
                    File.Replace(temporary, path, null);
                else
                    File.Move(temporary, path);
            }
            finally
            {
                if (File.Exists(temporary))
                    File.Delete(temporary);
            }
        }

        private void Plan(string request)
        {
            var host = Decode(File.ReadAllText(Path.Combine(session, "host.txt"), Utf8));
            var local = Decode(File.ReadAllText(Path.Combine(session, "local.txt"), Utf8), true);
            var installed = InstalledMods();
            var sources = new List<string>();
            string reason = "settings";
            if (host.Enabled != local.Enabled)
                reason = host.Enabled ? "enable" : "disable";
            else if (!host.Mods.Select(m => m.Id).SequenceEqual(local.Mods.Select(m => m.Id)))
                reason = "list";
            else if (Encode(host).Split('\n')[3] == Encode(local).Split('\n')[3])
                reason = "ready";

            foreach (var mod in host.Mods)
            {
                var matches = installed.Where(item => item.Entry.Id == mod.Id).ToList();
                if (matches.Count > 1)
                    throw new IOException("请清理重复的 Mod「" + mod.Folder + "」。");
                var existing = matches.SingleOrDefault();
                if (existing != null && existing.ClientOnly)
                    throw new IOException("请核对本地专用 Mod 清单「" + mod.Folder + "」。");
                if (existing != null && existing.Entry.Folder == mod.Folder && existing.Entry.Version == mod.Version)
                    continue;
                if (!WorkshopId(mod.Id))
                    throw new IOException("请与房主对齐本地 Mod「" + mod.Folder + "」及其版本。");
                sources.Add(mod.Id);
                reason = "install";
            }
            if (reason != "ready")
                Console.WriteLine("Mod 同步差异 " + reason + DescribeMismatch(local, host));
            Publish(Path.Combine(session, "plan-ready.txt"),
                request + "\n" + reason + "\n" + String.Join(",", sources) + "\n", Utf8);
        }

        private bool Apply(bool checkOnly)
        {
            string hostWire = File.ReadAllText(Path.Combine(session, "host.txt"), Utf8);
            bool repairMap = hostWire == "MiniMAPI";
            var profile = repairMap ? new ModProfile { Enabled = true } : Decode(hostWire);
            var locations = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var line in File.ReadAllLines(Path.Combine(session, "items.txt"), Utf8))
            {
                var pair = line.Split(new[] { '\t' }, 2);
                if (pair.Length != 2 || !WorkshopId(pair[0]) || locations.ContainsKey(pair[0]) ||
                    !Path.IsPathRooted(pair[1]))
                    throw new IOException("请核对 Steam 工坊下载目录。");
                locations.Add(pair[0], pair[1]);
            }
            var installed = InstalledMods();
            if (repairMap)
            {
                var map = installed.FirstOrDefault(item => item.Entry.Id == MinimapId && item.Entry.Version != IncompleteMap);
                string source;
                if (map == null && locations.TryGetValue(MinimapId, out source) && Directory.Exists(source) && Plain(source))
                    map = ReadMod(source, MinimapId);
                if (map == null || map.Entry.Version == IncompleteMap || map.Entry.Folder != "minimapi")
                    throw new IOException("请在 Steam 工坊更新 MiniMAPI（1978904635）后重新建房。");
                profile.Mods.Add(map.Entry);
            }
            var chosen = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var actions = new List<Action>();
            var undo = new Stack<Action>();
            string backup = Path.Combine(Path.GetDirectoryName(mods), "BetterMultiplayerBackups");
            RequirePlain(backup);
            backup = Path.Combine(backup, "mod-sync-" + Guid.NewGuid().ToString("N"));

            foreach (var mod in profile.Mods)
            {
                var matching = installed.Where(item => item.Entry.Id == mod.Id).ToList();
                if (matching.Count > 1)
                    throw new IOException("请清理重复的 Mod「" + mod.Folder + "」。");
                var existing = matching.SingleOrDefault();
                if (existing != null && existing.ClientOnly)
                    throw new IOException("请核对本地专用 Mod 清单「" + mod.Folder + "」。");
                string target = existing == null ? Path.Combine(mods, mod.Folder + "_" + mod.Id) : existing.Path;
                if (existing == null || existing.Entry.Version != mod.Version || existing.Entry.Folder != mod.Folder)
                {
                    string source;
                    if (!WorkshopId(mod.Id) || !locations.TryGetValue(mod.Id, out source) || !Directory.Exists(source) || !Plain(source))
                        throw new IOException("请与房主对齐本地 Mod 或工坊版本「" + mod.Folder + "」。");
                    var downloaded = ReadMod(source, mod.Id);
                    if (downloaded == null || IsClientOnlyMod(source, downloaded.Entry) || downloaded.Entry.Folder != mod.Folder || downloaded.Entry.Version != mod.Version ||
                        existing == null && Directory.Exists(target))
                        throw new IOException("请与房主核对工坊版本「" + mod.Folder + "」。");
                    if (checkOnly)
                    {
                        if (!repairMap) PlanSettings(mod, actions, backup, undo);
                        continue;
                    }
                    var staged = Path.Combine(backup, "new-" + mod.Id);
                    CopyWorkshop(source, staged);
                    string metadata = Path.Combine(staged, "metadata.xml");
                    var document = ReadMetadata(metadata);
                    if ((string)document.Element("id") != mod.Id)
                    {
                        document.SetElementValue("id", mod.Id);
                        document.Save(metadata);
                    }
                    var old = Path.Combine(backup, "old-" + mod.Id);
                    actions.Add(() =>
                    {
                        Directory.CreateDirectory(mods);
                        if (Directory.Exists(target))
                        {
                            Directory.Move(target, old);
                            undo.Push(() => Directory.Move(old, target));
                        }
                        Directory.Move(staged, target);
                        undo.Push(() => Directory.Move(target, staged));
                    });
                }
                chosen.Add(target, mod.Id);
                var flag = Path.Combine(target, "disable.it");
                actions.Add(() => ChangeFile(flag, null, Utf8, backup, undo));
                if (!repairMap) PlanSettings(mod, actions, backup, undo);
            }
            if (checkOnly)
                return profile.Enabled;
            if (profile.Enabled && !repairMap)
            {
                foreach (var extra in installed.Where(item => !item.ClientOnly && !chosen.ContainsKey(item.Path)))
                {
                    var flag = Path.Combine(extra.Path, "disable.it");
                    if (!File.Exists(flag))
                        actions.Add(() => ChangeFile(flag, "", Utf8, backup, undo));
                }
            }
            try
            {
                foreach (var change in actions)
                    change();
                if (repairMap)
                {
                    var enabled = EnabledMods(InstalledMods(), new List<string>());
                    if (!enabled.Any(item => item.Entry.Id == MinimapId && item.Entry.Version == profile.Mods[0].Version))
                        throw new IOException("请检查 MiniMAPI 安装目录。");
                    return true;
                }
                Export(profile.Enabled);
                string localWire = File.ReadAllText(Path.Combine(session, "local.txt"), Utf8);
                if (localWire.Split('\n')[3] != hostWire.Split('\n')[3])
                    throw new IOException("请核对同步后的 Mod 组合" + DescribeMismatch(Decode(localWire, true), profile) + "。");
            }
            catch
            {
                var failures = new List<Exception>();
                while (undo.Count > 0)
                {
                    try { undo.Pop()(); }
                    catch (Exception rollback) { failures.Add(rollback); }
                }
                if (failures.Count > 0)
                    throw new AggregateException("请检查同步备份「" + backup + "」。", failures);
                throw;
            }
            return profile.Enabled;
        }

        private void PlanSettings(ModEntry mod, List<Action> actions, string backup, Stack<Action> undo)
        {
            string folder = SettingsDirectory(mod);
            foreach (string name in ConfigFiles)
            {
                string path = Path.Combine(folder, name), value;
                mod.Settings.TryGetValue(name, out value);
                if (value != null || File.Exists(path))
                    actions.Add(() => ChangeFile(path, value, Utf8, backup, undo));
            }
            if (mod.Id == MenuId && mod.Folder == "mod_config_menu_cn")
            {
                foreach (string slot in Slots)
                {
                    string path = Path.Combine(folder, slot), value;
                    var record = ReadObject(path);
                    if (mod.Settings.TryGetValue(slot, out value))
                        record[MenuKey] = value;
                    else if (!record.Remove(MenuKey))
                        continue;
                    string contents = Canonical(record);
                    if (Utf8.GetByteCount(contents) > MaxSettings)
                        throw new IOException("请检查 Mod Config Menu 存档大小。");
                    actions.Add(() => ChangeFile(path, contents, Utf8, backup, undo));
                }
                return;
            }
            if (FullSlotSyncIds.Contains(mod.Id))
            {
                foreach (string slot in Slots)
                {
                    string path = Path.Combine(folder, slot), value;
                    if (mod.Settings.TryGetValue(slot, out value))
                    {
                        actions.Add(() => ChangeFile(path, value, Utf8, backup, undo));
                    }
                    else
                    {
                        var localObj = ReadObject(path);
                        if (localObj.Count > 0)
                        {
                            actions.Add(() => ChangeFile(path, null, Utf8, backup, undo));
                        }
                    }
                }
            }
        }

        private static string DescribeMismatch(ModProfile actual, ModProfile expected)
        {
            if (actual.Enabled != expected.Enabled)
                return "（Mod 总开关）";
            var local = actual.Mods.ToDictionary(m => m.Id, StringComparer.Ordinal);
            foreach (var mod in expected.Mods)
            {
                ModEntry other;
                if (!local.TryGetValue(mod.Id, out other))
                    return "（缺少 " + mod.Folder + "）";
                if (other.Folder != mod.Folder || other.Version != mod.Version)
                    return "（版本或目录 " + mod.Folder + "）";
                foreach (string name in mod.Settings.Keys.Union(other.Settings.Keys, StringComparer.Ordinal))
                {
                    string left, right;
                    if (!mod.Settings.TryGetValue(name, out left) || !other.Settings.TryGetValue(name, out right) || left != right)
                        return "（配置文件 " + mod.Folder + "/" + name + "）";
                }
                local.Remove(mod.Id);
            }
            var extra = local.Values.FirstOrDefault();
            return extra == null ? "" : "（额外启用 " + extra.Folder + "）";
        }

        private static void ChangeFile(string path, string value, Encoding encoding, string backup, Stack<Action> undo)
        {
            RequirePlain(path);
            bool exists = File.Exists(path);
            if (!exists && value == null)
                return;
            if (exists && value != null && String.Equals(encoding.GetString(File.ReadAllBytes(path)), value, StringComparison.Ordinal))
                return;
            if (exists)
            {
                Directory.CreateDirectory(backup);
                string original = Path.Combine(backup, Guid.NewGuid().ToString("N") + "-" + Path.GetFileName(path));
                File.Copy(path, original);
                undo.Push(() => File.Copy(original, path, true));
            }
            else
                undo.Push(() => File.Delete(path));
            if (value == null)
                File.Delete(path);
            else
                Publish(path, value, encoding);
        }

        private static void CopyWorkshop(string source, string target)
        {
            RequirePlain(source);
            Directory.CreateDirectory(target);
            foreach (var path in Directory.GetFiles(source))
            {
                RequirePlain(path);
                var name = Path.GetFileName(path);
                if (!name.Equals("disable.it", StringComparison.OrdinalIgnoreCase))
                    File.Copy(path, Path.Combine(target, name));
            }
            foreach (var path in Directory.GetDirectories(source))
                CopyWorkshop(path, Path.Combine(target, Path.GetFileName(path)));
        }
    }
}
