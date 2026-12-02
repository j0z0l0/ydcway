"""从设计稿母图生成各平台图标。

母图：apps/client/icon/app_icon_master.png（设计稿原件，767×767）
用法：python scripts/gen_icons.py

规则
  1. 旧式方形图标（Android 8 以下 / 部分启动器）：用母图原样，保留外框。
  2. 自适应图标前景层（Android 8+）：母图内缩 15% 去掉外框，四周补 6% 纸色留白，
     内容落在 108dp 画布中央 72dp 安全区，图层背景透明，底色由
     res/values/ic_launcher_background.xml 提供。
  3. Windows ico：48px 及以上保留外框；32/24/16 用去框版（留白收到 2%），
     否则小尺寸支撑不住两层描边，缩下去会糊成一团。
"""
import os

from PIL import Image

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.join(HERE, 'apps', 'client')
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
MASTER = os.path.join(ROOT, 'icon', 'app_icon_master.png')
PAPER = (249, 245, 240)
CROP_FRAC = 0.15          # 去掉外框所需的内缩比例（实测：0.15 恰好清掉红色细框）
SMALL_PAD_FRAC = 0.02     # 小尺寸留白


def core_icon(pad_frac=0.06):
    """去框版：只留云与三个圆点。"""
    src = Image.open(MASTER).convert('RGB')
    w, h = src.size
    ins = int(w * CROP_FRAC)
    inner = src.crop((ins, ins, w - ins, h - ins))
    pad = int(inner.size[0] * pad_frac)
    canvas = Image.new('RGB', (inner.size[0] + pad * 2,) * 2, PAPER)
    canvas.paste(inner, (pad, pad))
    return canvas


def main():
    src = Image.open(MASTER).convert('RGB')
    core = core_icon()
    small = core_icon(SMALL_PAD_FRAC)

    # 1) 旧式方形
    for d, s in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        src.resize((s, s), Image.LANCZOS).save('%s/mipmap-%s/ic_launcher.png' % (RES, d), 'PNG', optimize=True)

    # 2) 自适应前景层
    for d, canvas_px in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
        safe = int(canvas_px * 2 / 3)
        layer = Image.new('RGBA', (canvas_px, canvas_px), (0, 0, 0, 0))
        fg = core.resize((safe, safe), Image.LANCZOS).convert('RGBA')
        off = (canvas_px - safe) // 2
        layer.paste(fg, (off, off))
        layer.save('%s/mipmap-%s/ic_launcher_foreground.png' % (RES, d), 'PNG', optimize=True)

    # 3) Windows ico
    sizes = (256, 128, 64, 48, 32, 24, 16)
    frames = []
    for s in sizes:
        use = src if s >= 48 else small
        frames.append(use.resize((s, s), Image.LANCZOS))
    frames[0].save(ROOT + '/windows/runner/resources/app_icon.ico', format='ICO',
                   sizes=[(s, s) for s in sizes], append_images=frames[1:])
    print('图标已生成：安卓 5 档 + 自适应前景 5 档 + Windows ico 7 档')


if __name__ == '__main__':
    main()