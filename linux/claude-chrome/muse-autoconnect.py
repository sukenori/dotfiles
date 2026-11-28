import os, sys, time
sys.path.insert(0, os.path.expanduser("~/tools/pylib"))
from Xlib import display, X
from Xlib.ext import xtest

# 専用Chrome起動後の自動接続: 窓を待つ→ツールバーのClaudeアイコンをクリック→接続が張れたら窓を隠す
d = display.Display(os.environ.get("DISPLAY", ":0"))
root = d.screen().root

def find_chrome():
    found = []
    def walk(win):
        try: cls = win.get_wm_class()
        except Exception: cls = None
        if cls and any("chrome" in c.lower() for c in cls if c):
            g = win.get_geometry(); found.append((g.width*g.height, win))
        try: children = win.query_tree().children
        except Exception: children = []
        for ch in children: walk(ch)
    walk(root)
    found.sort(key=lambda t: t[0], reverse=True)
    return found[0][1] if found else None

win = None
for _ in range(45):
    win = find_chrome()
    if win is not None: break
    time.sleep(2)
if win is None:
    print("CHROME_WINDOW_NOT_FOUND"); sys.exit(1)

time.sleep(20)  # ツールバーと拡張の準備が整うまで待つ
g = win.get_geometry()
xy = root.translate_coords(win, 0, 0)
# Claudeアイコンは右端から約179px・上から約61px（1908幅での実測から右端基準で算出）
tx, ty = xy.x + g.width - 179, xy.y + 61
win.configure(stack_mode=X.Above)
d.set_input_focus(win, X.RevertToParent, X.CurrentTime); d.sync(); time.sleep(0.5)
root.warp_pointer(tx, ty); d.sync(); time.sleep(0.3)
xtest.fake_input(d, X.ButtonPress, 1); d.sync(); time.sleep(0.12)
xtest.fake_input(d, X.ButtonRelease, 1); d.sync()
print("MUSE_ICON_CLICKED", tx, ty)
time.sleep(15)  # パネルが開いて接続が張れるまで待つ
# 仮想ディスプレイ(:99)では隠す必要がないので、実ディスプレイのときだけ隠す
if os.environ.get("DISPLAY", ":0") == ":0":
    win.unmap(); d.sync()
    print("WINDOW_HIDDEN")
