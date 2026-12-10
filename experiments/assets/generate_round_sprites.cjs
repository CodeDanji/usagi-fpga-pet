// Draw the rock-paper-scissors and swipe poses on the original happy sprite.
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

function ellipse(x, y, cx, cy, rx, ry, angle = 0) {
  const dx = x - cx, dy = y - cy;
  const u = Math.cos(angle) * dx + Math.sin(angle) * dy;
  const v = -Math.sin(angle) * dx + Math.cos(angle) * dy;
  return (Math.hypot(u / rx, v / ry) - 1) * Math.min(rx, ry);
}

// Each arm starts at the shoulder. The forearm goes behind the cheek and
// the rounded paw folds forward where it meets the edge of the face.
const swipePoses = [
  { left: true, arm: [[40, 98, 30, 94, 6.2], [30, 94, 20, 82, 5.2]], paw: [17, 77, 6.2, 8, -0.52] },
  { left: true, arm: [[40, 98, 31, 92, 6.2], [31, 92, 24, 77, 5.2]], paw: [23, 74, 6.1, 8, 0.08] },
  { left: false, arm: [[88, 98, 101, 91, 5.8], [101, 91, 110, 76, 4.6], [110, 76, 110, 64, 4.3]], paw: [107, 59, 7.3, 6, 0.48] },
  { left: false, arm: [[88, 98, 102, 91, 5.8], [102, 91, 112, 77, 4.9], [112, 77, 111, 69, 4.7]], paw: [104, 65, 7.7, 5.7, 0.37] }
];

for (const { left, arm: segments, paw } of swipePoses) {
  const pixels = [...happy];
  const [pawX, pawY] = paw;
  for (let y = 44; y <= 107; y++) {
    for (let x = left ? 7 : 81; x <= (left ? 46 : 122); x++) {
      const offset = y * 128 + x;
      const head = ellipse(x, y, 64, 68, 45, 31);
      const body = ellipse(x, y, 64.5, 102, 24.5, 19);
      const forearm = Math.min(...segments.map(segment => capsule(x, y, ...segment)));
      const tip = ellipse(x, y, ...paw);
      const outline = Math.min(forearm, tip);

      // Remove the lowered arm, keeping the original face and rebuilding the
      // small part of the torso outline that was behind the old shoulder.
      if (head > 0.2 && y >= 90 && y <= 105 && (left ? x >= 27 && x <= 43 : x >= 86 && x <= 102)) {
        pixels[offset] = body > 0 ? "0" : body > -1.2 ? "d" : "1";
      }
      if (outline > 0) continue;
      if (head <= -0.45 && tip > 0) continue;
      if (body <= -1 && y >= 94 && forearm > -2) continue;

      const seam = tip < -1.2 && head < -0.45;
      const rim = seam ? tip : outline;
      if (rim > -0.95 || (head < -0.45 && tip > -0.95)) pixels[offset] = head < 0 || body < 0 ? "d" : "6";
      else if (rim > -2.1 && (y >= pawY + 1 || x >= pawX + 2)) pixels[offset] = "5";
      else if (tip < -1.8 && y < pawY - 2 && x <= pawX) pixels[offset] = "f";
      else if (tip < -1.7 && x === pawX - 2 && y >= pawY && y <= pawY + 1) pixels[offset] = "5";
      else if (tip >= 0 && y > pawY + 6 && (left ? x < 28 : x > 107)) pixels[offset] = "a";
      else pixels[offset] = "1";
    }
  }
  frames.push(pixels.join(""));
}

const data = frames.join("");
const rows = data.match(/.{128}/g).map(row => row.split("").join(" "));
fs.writeFileSync(path.join(romDir, "usagi_round_128x128.mem"), rows.join("\n") + "\n");
const htmlPath = path.join(root, "docs/usagi-fpga-simulator.html");
const html = fs.readFileSync(htmlPath, "utf8");
const slot = /(<script id="round-rom" type="text\/plain">)[0-9a-f]*(<\/script>)/i;
if (!slot.test(html)) throw new Error("Cannot find browser round sprite ROM slot");
fs.writeFileSync(htmlPath, html.replace(slot, (_, open, close) => open + data + close));
