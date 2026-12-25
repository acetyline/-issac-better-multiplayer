using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

internal sealed class FriendsGameImage
{
    private static readonly string[] SteamImports = {
        "SteamAPI_GetHSteamUser", "SteamAPI_RegisterCallback", "SteamAPI_RegisterCallResult",
        "SteamAPI_RunCallbacks", "SteamAPI_Shutdown", "SteamAPI_UnregisterCallback",
        "SteamAPI_UnregisterCallResult", "SteamInternal_ContextInit",
        "SteamInternal_FindOrCreateUserInterface", "SteamInternal_SteamAPI_Init"
    };

    private readonly byte[] bytes, legacy;
    private readonly bool j514, j522, j527;
    private readonly int sections, sectionCount, bootstrapOffset;
    internal readonly bool NeedsChineseBootstrap;
    internal string Build { get { return j527 ? "J527" : j522 ? "J522" : j514 ? "J514" : "J511"; } }

    internal FriendsGameImage(string executable, byte[] steam, bool hasChineseBootstrapDll = false, bool hasChinesePatchMod = false)
    {
        bytes = File.ReadAllBytes(executable);
        j514 = IsBuild(bytes, 9539592, 0x140, 0x6b0775bf);
        j522 = IsBuild(bytes, 9581064, 0x148, 0x6b2c6ab9);
        j527 = IsBuild(bytes, 9581064, 0x148, 0x6b2e00d5);
        if ((!j527 && !j522 && !j514 && !IsBuild(bytes, 9537032, 0x140, 0x6b01d5e1)) ||
            !IsBuild(steam, 266336, 0x108, 0x672a8ef8))
            throw new IOException("当前启动配置适用于 Windows Steam 版 Repentance+ 1.9.7.19.J511、1.9.7.20.J514、1.9.7.21.J522 和 1.9.7.22.J527。");

        int header = BitConverter.ToInt32(bytes, 0x3c);
        int optional = header + 24;
        sections = optional + BitConverter.ToUInt16(bytes, header + 20);
        sectionCount = BitConverter.ToUInt16(bytes, header + 6);
        if (sectionCount == 0 || sections + 40 * sectionCount > bytes.Length)
            throw InvalidImage();
        RedirectSteam(Offset(BitConverter.ToUInt32(bytes, optional + 104), 20));

        bootstrapOffset = Offset(Rva(0x7a1694, 0x7a2754, 0x7ab040, 0x7ab020), 8);
        string bootstrap = Encoding.ASCII.GetString(bytes, bootstrapOffset, 8);
        if (bootstrap != "userenv\0" && bootstrap != "bootstp\0") throw InvalidImage();
        bool patchedInExe = bootstrap == "bootstp\0";
        if (patchedInExe && !hasChineseBootstrapDll)
        {
            // Original exe was patched for CN Patch, but bootstp.dll is missing; fall back to system userenv
            // so installation and launch succeed instead of failing with a missing DLL error.
            Encoding.ASCII.GetBytes("userenv\0").CopyTo(bytes, bootstrapOffset);
            NeedsChineseBootstrap = false;
        }
        else if (!patchedInExe && bootstrap == "userenv\0" && hasChineseBootstrapDll && hasChinesePatchMod)
        {
            // CN Patch (3568677664) and bootstp.dll are present in the game folder; enable bootstp in the
            // multiplayer copy automatically even if the original exe was not patched first.
            Encoding.ASCII.GetBytes("bootstp\0").CopyTo(bytes, bootstrapOffset);
            NeedsChineseBootstrap = true;
        }
        else
        {
            NeedsChineseBootstrap = patchedInExe;
        }

        // The Mod prompts and recovery calls must match the shipped game.
        uint rebuild = Rva(0x5165b0, 0x516aa0, 0x51cfa0, 0x51d190);
        ExpectCall(Rva(0x50961f, 0x509b0f, 0x51000f, 0x5101df), Rva(0x52a080, 0x52a590, 0x530b70, 0x530d60));
        ExpectCall(Rva(0x5098da, 0x509dca, 0x5102ca, 0x51049a), rebuild);
        ExpectCall(Rva(0x509c7a, 0x50a16a, 0x51066a, 0x51083a), rebuild);
        Replace(Rva(0x521108, 0x521618, 0x527bf8, 0x527dd8), new byte[] { 0x74, 0x2a }, new byte[] { 0x74, 0x0a });
        Replace(Rva(0x521112, 0x521622, 0x527c02, 0x527de2), new byte[] { 0x74, 0x12 }, new byte[] { 0x74, 0 });

        legacy = (byte[])bytes.Clone();
        Replace(Rva(0x53abc8, 0x53b0e8, 0x541728, 0x5418f8),
            new byte[] { 0x8b, 0x75, 0x08, 0x89, 0xb1, 0xc0, 0, 0, 0 }, new byte[] { 0x6a, 0x01, 0x5e });
        Replace(Rva(0x59a2fe, 0x59a96e, 0x5a22ee, 0x5a24ee),
            new byte[] { 0x0f, 0x85, 0x8f, 0, 0, 0 }, new byte[] { 0xe9, 0xd8, 0, 0, 0, 0x90 });
        Replace(Rva(0x643014, 0x643684, 0x64b274, 0x64b474), new byte[] { 0x74, 0x45, 0x80, 0x0d }, new byte[] { 0xeb, 0x45 });
        Replace(Rva(0x66fe50, 0x6704a0, 0x678270, 0x678400), (j522 || j527) ? new byte[] { 0x55, 0x8b, 0xec, 0x56, 0x8b, 0x75, 0x08 } :
            new byte[] { 0x55, 0x8b, 0xec, 0x6a, 0xff, 0x68 }, new byte[] { 0xc2, 0x04, 0 });
    }

    private static bool IsBuild(byte[] image, int size, int header, uint stamp)
    {
        return image.Length == size && BitConverter.ToUInt16(image, 0) == 0x5a4d &&
            BitConverter.ToInt32(image, 0x3c) == header && BitConverter.ToUInt32(image, header) == 0x4550 &&
            BitConverter.ToUInt16(image, header + 4) == 0x14c &&
            BitConverter.ToUInt16(image, header + 24) == 0x10b &&
            BitConverter.ToUInt32(image, header + 8) == stamp;
    }

    private uint Rva(uint v511, uint v514, uint v522, uint v527) { return j527 ? v527 : j522 ? v522 : j514 ? v514 : v511; }

    private IOException InvalidImage()
    {
        return new IOException("请通过 Steam 验证 Repentance+ " + Build + " 的安装文件。");
    }

    private int Offset(uint rva, int length)
    {
        for (int index = 0; index < sectionCount; index++)
        {
            int section = sections + 40 * index;
            uint address = BitConverter.ToUInt32(bytes, section + 12);
            uint size = BitConverter.ToUInt32(bytes, section + 16);
            if (rva < address || (ulong)(rva - address) + (uint)length > size)
                continue;
            ulong offset = (ulong)BitConverter.ToUInt32(bytes, section + 20) + rva - address;
            if (offset + (uint)length <= (uint)bytes.Length)
                return (int)offset;
            break;
        }
        throw InvalidImage();
    }

    private string ImportName(int offset)
    {
        int end = Array.IndexOf(bytes, (byte)0, offset, Math.Min(129, bytes.Length - offset));
        if (end < 0)
            throw InvalidImage();
        return Encoding.ASCII.GetString(bytes, offset, end - offset);
    }

    private void RedirectSteam(int imports)
    {
        int steam = -1;
        for (int index = 0; index < 64; index++)
        {
            int descriptor = imports + index * 20;
            if (descriptor + 20 > bytes.Length)
                throw InvalidImage();
            uint name = BitConverter.ToUInt32(bytes, descriptor + 12);
            if (name == 0)
                break;
            int target = Offset(name, 1);
            if (!String.Equals(ImportName(target), "steam_api.dll", StringComparison.OrdinalIgnoreCase))
                continue;
            if (steam >= 0)
                throw InvalidImage();
            steam = target;
            uint lookup = BitConverter.ToUInt32(bytes, descriptor);
            if (lookup == 0)
                lookup = BitConverter.ToUInt32(bytes, descriptor + 16);
            var expected = new HashSet<string>(SteamImports, StringComparer.Ordinal);
            for (int entry = 0; entry <= SteamImports.Length; entry++)
            {
                uint import = BitConverter.ToUInt32(bytes, Offset(lookup + (uint)(entry * 4), 4));
                if (import == 0)
                    break;
                if ((import & 0x80000000) != 0 || !expected.Remove(ImportName(Offset(import, 3) + 2)))
                    throw InvalidImage();
            }
            if (expected.Count != 0)
                throw InvalidImage();
        }
        if (steam < 0)
            throw InvalidImage();
        Encoding.ASCII.GetBytes("bm_steam.dll\0").CopyTo(bytes, steam);
    }

    private void ExpectCall(uint site, uint target)
    {
        int offset = Offset(site, 5);
        if (bytes[offset] != 0xe8 || site + 5L + BitConverter.ToInt32(bytes, offset + 1) != target)
            throw InvalidImage();
    }

    private void Replace(uint rva, byte[] expected, byte[] replacement)
    {
        int offset = Offset(rva, expected.Length);
        for (int index = 0; index < expected.Length; index++)
            if (bytes[offset + index] != expected[index])
                throw InvalidImage();
        replacement.CopyTo(bytes, offset);
    }

    internal static bool Matches(string path, byte[] expected)
    {
        return File.Exists(path) && Matches(File.ReadAllBytes(path), expected);
    }

    private static bool Matches(byte[] actual, byte[] expected)
    {
        if (actual.Length != expected.Length)
            return false;
        for (int index = 0; index < actual.Length; index++)
            if (actual[index] != expected[index])
                return false;
        return true;
    }

    internal bool Matches(string path) { return Matches(path, bytes); }

    internal void Publish(string path)
    {
        if (File.Exists(path))
        {
            var existing = File.ReadAllBytes(path);
            if (Matches(existing, bytes)) return;
            if (existing.Length != bytes.Length) throw InvalidImage();
            string loader = Encoding.ASCII.GetString(existing, bootstrapOffset, 8);
            if (loader != "userenv\0" && loader != "bootstp\0") throw InvalidImage();
            Array.Copy(bytes, bootstrapOffset, existing, bootstrapOffset, 8);
            if (!Matches(existing, bytes) && !Matches(existing, legacy))
                throw new IOException("请先备份联机副本「" + path + "」。");
        }
        FriendsInstallation.Publish(path, temporary => File.WriteAllBytes(temporary, bytes));
    }
}
