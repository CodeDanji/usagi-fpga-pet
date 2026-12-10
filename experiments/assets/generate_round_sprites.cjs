// Extend the original happy pose with three full, palette-matched sprites.
const fs = require("node:fs");
const path = require("node:path");
const root = path.resolve(__dirname, "../..");
const romDir = path.join(root, "final.srcs/sources_1/rom");
const original = fs.readFileSync(path.join(romDir, "usagi_128x128.mem"), "utf8").replace(/\s/g, "");
if (!/^[0-9a-f]{32768}$/i.test(original)) throw new Error("Unexpected Usagi base ROM");
const happy = original.slice(16384);

function capsule(x, y, x0, y0, x1, y1, radius) {
  const dx = x1 - x0, dy = y1 - y0;
  const length = dx * dx + dy * dy;
  const t = length ? Math.max(0, Math.min(1, ((x - x0) * dx + (y - y0) * dy) / length)) : 0;
  return Math.hypot(x - x0 - t * dx, y - y0 - t * dy) - radius;
}

const arm = [[87, 98, 101, 98, 6], [101, 98, 108, 89, 6.25]];
const poses = [
  // Closed paw, with rounded knuckles and a tucked thumb.
  [[104, 88, 115, 87, 5.5], [106, 83, 109, 81, 4.6],
   [111, 81, 115, 82, 4.5], [115, 83, 116, 87, 4.8], [105, 86, 109, 90, 4.5]],
  // Five short, rounded toes of the open paw.
  [[105, 91, 116, 87, 5.1], [106, 87, 100, 80, 2.8],
   [106, 85, 105, 76, 2.7], [110, 84, 110, 72, 2.7],
   [114, 85, 116, 74, 2.65], [117, 88, 122, 79, 2.65]],
  // Two long toes and folded lower toes form the scissors pose.
  [[105, 91, 115, 88, 5.4], [108, 86, 101, 73, 3.3],
   [112, 85, 118, 71, 3.3], [112, 88, 118, 85, 3.5]]
];
const oldPawEdge = [92, 91, 90, 89, 89, 88, 88, 89, 89, 90, 90, 89, 88];
const frames = poses.map((pose, i) => {
  const pixels = [...happy];
  const silhouette = [...arm, ...pose];
  for (let y = 65; y < 109; y++) {
    for (let x = 82; x < 128; x++) {
      const offset = y * 128 + x;
      const edge = oldPawEdge[y - 91];
      if (edge !== undefined && x >= edge) pixels[offset] = "0";
      const distance = Math.min(...silhouette.map(coordinates => capsule(x, y, ...coordinates)));
      if (distance > 0) {
        if (x === edge && x > 88 && happy[offset] !== "0") pixels[offset] = "d";
        continue;
      }
      // Leave the old shoulder tone visible where the new arm joins the body.
      if (x < 93 && pixels[offset] !== "0") continue;
      if (distance > -1.15) pixels[offset] = x < 96 && y < 101 ? "d" : "6";
      else if (distance > -2.15 || (y >= 97 && x >= 96)) pixels[offset] = "5";
      else if (i !== 0 && ((x - 111) ** 2 / 15 + (y - 90) ** 2 / 8) <= 1) pixels[offset] = "7";
      else if (i === 0 && x >= 106 && x <= 109 && y === 83) pixels[offset] = "d";
      else if (y <= 84 && x <= 111) pixels[offset] = "4";
      else pixels[offset] = "1";
    }
  }
  return pixels.join("");
});
const data = frames.join("");
const rows = data.match(/.{128}/g).map(row => row.split("").join(" "));
fs.writeFileSync(path.join(romDir, "usagi_round_128x128.mem"), rows.join("\n") + "\n");
const htmlPath = path.join(root, "docs/usagi-fpga-simulator.html");
const html = fs.readFileSync(htmlPath, "utf8");
const slot = /(<script id="round-rom" type="text\/plain">)[0-9a-f]*(<\/script>)/i;
if (!slot.test(html)) throw new Error("Cannot find browser round sprite ROM slot");
fs.writeFileSync(htmlPath, html.replace(slot, (_, open, close) => open + data + close));
