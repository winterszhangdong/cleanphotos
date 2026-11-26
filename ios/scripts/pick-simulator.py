#!/usr/bin/env python3
"""为 make ios-install-sim 选一台可用模拟器。成功时打印 udid<TAB>name<TAB>state。"""
import json
import sys

DEFAULT_NAME = "iPhone 17"


def runtime_label(key):
    return key.rsplit(".", 1)[-1]


def load(path):
    data = json.load(open(path))
    devices = []
    for runtime, group in data.get("devices", {}).items():
        label = runtime_label(runtime)
        for dev in group:
            udid = dev.get("udid") or ""
            if not udid:
                continue
            devices.append({
                "name": dev.get("name") or "Simulator",
                "udid": udid,
                "state": dev.get("state") or "Shutdown",
                "runtime": label,
            })
    return devices


def listing(devs):
    return "\n".join(f"  {d['name']}  {d['runtime']}  {d['udid']}" for d in devs)


def choose(devices, query):
    query = (query or "").strip()
    if query:
        by_udid = [d for d in devices if d["udid"] == query]
        if len(by_udid) == 1:
            return by_udid[0]
        named = [d for d in devices if d["name"] == query]
        if len(named) == 1:
            return named[0]
        if len(named) > 1:
            sys.exit(f"有多台名为 {query} 的模拟器，用 IOS_SIMULATOR=UDID 指定一台：\n" + listing(named))
        sys.exit(f"没有名为或 UDID 为 {query} 的可用模拟器")
    booted = [d for d in devices if d["state"] == "Booted"]
    if len(booted) == 1:
        return booted[0]
    if len(booted) > 1:
        sys.exit("开着多台模拟器，用 IOS_SIMULATOR=名字或UDID 指定一台：\n" + listing(booted))
    named = [d for d in devices if d["name"] == DEFAULT_NAME]
    if len(named) == 1:
        return named[0]
    if len(named) > 1:
        sys.exit(f"有多台 {DEFAULT_NAME}，用 IOS_SIMULATOR=UDID 指定一台：\n" + listing(named))
    sys.exit(f"没有已开机的模拟器，也没有名为 {DEFAULT_NAME} 的可用模拟器")


def main():
    devices = load(sys.argv[1])
    query = sys.argv[2] if len(sys.argv) > 2 else ""
    chosen = choose(devices, query)
    print(f"{chosen['udid']}\t{chosen['name']}\t{chosen['state']}")


if __name__ == "__main__":
    main()
