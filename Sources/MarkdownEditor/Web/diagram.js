let sequence = 0;

// Mermaid waits for the picture of an image node, and gives up on the whole diagram if it cannot have
// it. A picture the page may not load is replaced with an empty one.
const decode = HTMLImageElement.prototype.decode;
HTMLImageElement.prototype.decode = function () {
  return decode.call(this).catch(() => {
    this.src = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
    return decode.call(this);
  });
};

// Gives null for a source that cannot be drawn. That the page itself does not work is thrown.
async function renderMermaid(source, configuration) {
  const { default: mermaid } = await import("./mermaid/mermaid.esm.min.mjs");
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: "strict",
    ...configuration,
  });
  const out = document.getElementById("out");
  try {
    const { svg } = await mermaid.render("diagram" + sequence++, source);
    out.innerHTML = svg;
  } catch {
    return null;
  } finally {
    document.querySelectorAll("body > :not(#out)").forEach((node) => node.remove());
  }
  const element = out.querySelector("svg");
  const box = element.viewBox.baseVal;
  const width = Math.ceil(box.width);
  const height = Math.ceil(box.height);
  // A header line alone draws nothing, and `info` has no viewBox. WebKit never answers when asked
  // for a PDF of no size.
  const content = element.getBBox();
  if (!(width && height && content.width && content.height)) return null;
  element.setAttribute("width", width);
  element.setAttribute("height", height);
  element.style.maxWidth = "none";
  return [width, height];
}
