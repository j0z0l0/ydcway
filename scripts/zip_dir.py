#!/usr/bin/env python3
"""把整个目录打成 zip（保留顶层目录名，解压后是一个文件夹）。

用法：python scripts/zip_dir.py <目录> <输出 zip>
本机没装 zip 命令，用标准库代替。
"""
import os
import sys
import zipfile


def main() -> int:
    if len(sys.argv) != 3:
        print('用法: zip_dir.py <目录> <输出.zip>')
        return 2
    src, out = sys.argv[1], sys.argv[2]
    src = os.path.abspath(src)
    if not os.path.isdir(src):
        print(f'目录不存在: {src}')
        return 1
    root = os.path.dirname(src)
    count = 0
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for folder, _, files in os.walk(src):
            for name in files:
                path = os.path.join(folder, name)
                zf.write(path, os.path.relpath(path, root))
                count += 1
    size = os.path.getsize(out)
    print(f'ok {count} 个文件, {size / 1048576:.1f} MB -> {out}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
