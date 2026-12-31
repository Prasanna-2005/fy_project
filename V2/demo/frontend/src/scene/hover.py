
import io
p = r"C:\Users\prasanna\Documents\MATLAB\SRC_CODE\V2\demo\frontend\src\scene\MissionCanvas.tsx"
lines = io.open(p, encoding="utf-8").read().split("\n")
assert 'kind: "task", index: i, x' in lines[486], lines[486]
assert "onPointerOut" in lines[488], lines[488]
ind = "            "
lines[486] = lines[486] + "\n" + ind + "  setHoverTask(i);"
lines[488] = ind + "onPointerOut={() => {\n" + ind + "  onHover?.(null);\n" + ind + "  setHoverTask(null);\n" + ind + "}}"
io.open(p, "w", encoding="utf-8", newline="\n").write("\n".join(lines))
print("ok")
