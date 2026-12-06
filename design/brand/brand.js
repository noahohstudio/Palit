// Palit's brand, in one place (entry 173): the prototype's menu bar and the video's player both read it, so the logo goes in
// once and shows up everywhere. Since October 31 the mark is one rectangle (entry 321, card.svg), after our color cards and the
// simplicity and honesty of the product, beside "Palit" in Neue Haas Grotesk Display Pro 45 Light at -3% letter spacing
// (wordmark), filled with the last color you kept (the logo brief, entry 163). The film keeps the logo it was made with (entry 220: two squares, offset,
// their overlap open; palit-logo.svg as it came, mark.svg cut for masking), so the player and its charts read filmMark.
//
// To use the new logo: put it next to this file (an SVG is best) and set mark to its path from this folder, e.g. "mark.svg".
//   markMode "fill": the logo is a shape, filled with the last color you kept (the logo brief, entry 163)
//   markMode "image": the logo shows with its own colors
window.PALIT_BRAND = {
  name: "Palit",
  mark: "card.svg",
  markMode: "fill",
  // The brand's type (entries 321 and 324): Neue Haas Grotesk Display Pro at every size, never its Text Pro (Noah, October 31:
  // "Lets use the display pro instead of the text pro"; "I also think just using display pro everywhere instead of text pro
  // is effective"). It comes from Adobe Fonts on this Mac, so pages use it by its installed names, as "Palit Display" (below),
  // and fall back to the system font where it isn't installed; it's never served from the site. 45 Light is the weight
  display: {
    family: "\"Palit Display\", system-ui, -apple-system, sans-serif",
    faces: { 200: "Neue Haas Grotesk Display Pro 35 Extra Light", 300: "Neue Haas Grotesk Display Pro 45 Light", 400: "Neue Haas Grotesk Display Pro 55 Roman", 500: "Neue Haas Grotesk Display Pro 65 Medium" }
  },
  // The wordmark beside the mark: "-3 letter spacing for the logo", in 45 Light, the weight in the lockup Noah sent (its cap
  // height and width match at -3%)
  wordmark: { family: "\"Palit Display\", system-ui, -apple-system, sans-serif", weight: 300, tracking: "-0.03em" },
  // The logo the film was made with, for the player and viz.html (entry 220)
  filmMark: "mark.svg",
  // The speaker chips' colors: Claude's draft until Noah and Daeun pick theirs (entry 164)
  speakers: { Noah: "#d23c2a", Daeun: "#2fb3ad" },
  // The subtitles: each speaker's own hue, darkened in OKLCH (hue kept) to 7:1 on white (Noah, October 21, entry 284: "in the
  // hue of our colors, but still dark enough to be legible")
  subtitles: { Noah: "#b11403", Daeun: "#006460" }
};
(function () {
  // Paths here are from design/brand/, so pages elsewhere get the mark resolved from this script's own address
  var s = document.currentScript, B = window.PALIT_BRAND;
  // (a script the dashboard decrypts runs inline, so it carries its file's address in data-src)
  function resolve(p) { return p && !/^(data:|https?:|\/)/.test(p) ? new URL(p, s.src || s.getAttribute("data-src")).href : p; }
  if (s) { B.markUrl = resolve(B.mark); B.filmMarkUrl = resolve(B.filmMark); } else { B.markUrl = B.mark; B.filmMarkUrl = B.filmMark; }
  // The brand's faces, by their installed names, for any page that loads this file
  if (document.head && B.display) {
    var st = document.createElement("style");
    st.textContent = Object.keys(B.display.faces).map(function (w) {
      return "@font-face { font-family: \"Palit Display\"; font-weight: " + w + "; src: local(\"" + B.display.faces[w] + "\"); }";
    }).join("\n");
    document.head.appendChild(st);
  }
})();
