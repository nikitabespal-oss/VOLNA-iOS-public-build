#!/usr/bin/env python3
"""Verify the assembled device archive, not just the Xcode build directory."""
from argparse import ArgumentParser
from pathlib import Path, PurePosixPath
import plistlib
import struct
import subprocess
import tempfile
import zipfile

APP = "Payload/ProxyIP.app"
EXT = APP + "/PlugIns/ProxyIPTunnel.appex"
def check(ok, message):
    if not ok:
        raise ValueError(message)

def inspect_binary(data, name):
    # Input is intentionally a thin arm64 device executable. LC_BUILD_VERSION
    # differentiates device iOS (platform=2) from the arm64 simulator (7).
    check(len(data) >= 32, name + ": too short")
    magic, cpu, _, kind, ncmds, cmdsize, _, _ = struct.unpack_from("<8I", data)
    check((magic, cpu, kind) == (0xfeedfacf, 0x0100000c, 2), name + ": not an arm64 Mach-O executable")
    check(32 + cmdsize <= len(data), name + ": malformed Mach-O load commands")
    pos, device, loads = 32, False, []
    for _ in range(ncmds):
        tag, size = struct.unpack_from("<2I", data, pos)
        check(size >= 8 and pos + size <= 32 + cmdsize, name + ": malformed command")
        if tag == 0x32:  # LC_BUILD_VERSION
            platform, minimum = struct.unpack_from("<2I", data, pos + 8)
            check(platform == 2 and minimum == (17 << 16), name + ": unexpected target")
            device = True
        if tag in (0xc, 0x80000018, 0x8000001f, 0x80000023):  # dylib load commands
            offset, = struct.unpack_from("<I", data, pos + 8)
            loads.append(data[pos + offset:pos + size].split(b"\0")[0])
        pos += size
    check(device, name + ": no iOS device load command")
    check(not any(b'tun2proxy' in load.lower() for load in loads), name + ": expected a statically linked engine")

def verify(path, native=False):
    with zipfile.ZipFile(path) as z, tempfile.TemporaryDirectory() as work:
        paths = z.namelist()
        check(z.testzip() is None and len(paths) == len(set(paths)), "Damaged IPA or ambiguous paths")
        check(all(p.startswith("Payload/") and ".." not in PurePosixPath(p).parts for p in paths), "Unexpected payload layout")
        check(not any(p.endswith((".mobileprovision",".p12",".p8")) or "_CodeSignature/" in p or ".xcframework/" in p for p in paths), "Expected unsigned app without profiles or vendor build files")
        check([p for p in paths if p.endswith(".appex/Info.plist")]==[EXT + "/Info.plist"], "Expected exactly one embedded extension")
        plist = lambda prefix: plistlib.loads(z.read(prefix + "/Info.plist"))
        parent, child = plist(APP), plist(EXT)
        for prefix, properties, bundle, typ, exe in (
            (APP, parent, "com.bespal.proxyip", "APPL", "ProxyIP"),
            (EXT, child, "com.bespal.proxyip.tunnel", "XPC!", "ProxyIPTunnel")
        ):
            check(properties["CFBundleIdentifier"] == bundle and properties["CFBundlePackageType"] == typ, bundle + ": wrong metadata")
            check(properties["CFBundleShortVersionString"]=="0.1.0" and properties["CFBundleVersion"] == "1", bundle + ": version mismatch")
            check(properties["MinimumOSVersion"]=="17.0" and properties["CFBundleSupportedPlatforms"]==["iPhoneOS"], bundle + ": not a device build")
            check(properties["CFBundleExecutable"]==exe, bundle + ": wrong executable")
            info=z.getinfo(prefix+'/'+exe)
            check((info.external_attr>>16)&0o111 != 0, bundle + ": executable bit absent")
            data=z.read(info)
            inspect_binary(data,exe)
            if native:
                local=Path(work)/exe;local.write_bytes(data)
                architectures = subprocess.check_output(["xcrun", "lipo", "-archs", str(local)], text=True).split()
                check(architectures == ["arm64"], exe + ": unexpected architecture from lipo")
        point=child["NSExtension"]
        check(point["NSExtensionPointIdentifier"]=="com.apple.networkextension.packet-tunnel" and point["NSExtensionPrincipalClass"]=="ProxyIPTunnel.PacketTunnelProvider","Incorrect extension registration")
        check(APP+"/tun2proxy-LICENSE.txt" in paths, "Missing third-party license")
        print("Verified: ProxyIP 0.1.0 (1), iOS device arm64, embedded Packet Tunnel Provider, unsigned.")
if __name__=="__main__":
    cli=ArgumentParser()
    cli.add_argument("archive")
    cli.add_argument("--require-mach-tools",action="store_true")
    args=cli.parse_args(); verify(args.archive,args.require_mach_tools)
