const $ = (x) => document.getElementById(x);
let snapshot = { nodes: [] },
  detail = false;
const escapeHTML = (x) =>
  String(x ?? "—").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ],
  );
const icons = {
  overview:
    '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
  detailNav:
    '<rect x="3" y="4" width="18" height="6" rx="2"/><rect x="3" y="14" width="18" height="6" rx="2"/><path d="M6 7h1m-1 10h1"/>',
  refresh: '<path d="M20 7a8 8 0 1 0 0 9M20 2v5h-5"/>',
};
const icon = (k) =>
  '<svg aria-hidden="true" class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8">' +
  icons[k] +
  "</svg>";
for (const [id, label] of [
  ["overview", "节点总览"],
  ["detailNav", "逐卡明细"],
])
  $(id).innerHTML = icon(id) + "<span>" + label + "</span>";
const known = (c) => c.util != null && c.used != null,
  free = (c) => known(c) && c.util === 0 && c.used === 0,
  idle = (n) => n.cards.filter(free).length,
  percent = (x) => (x == null ? "—" : x.toFixed(1) + "%"),
  time = (x) =>
    x ? new Date(x).toLocaleTimeString("zh-CN", { hour12: false }) : "—";
const cardmem = (c) =>
  c.used == null
    ? "—"
    : (c.used / 1024).toLocaleString("zh-CN", { maximumFractionDigits: 2 }) +
      " / " +
      (c.total / 1024).toLocaleString("zh-CN", { maximumFractionDigits: 1 }) +
      " GiB";
function cardInfo(c) {
  return (
    "卡 " +
    c.id +
    " · " +
    c.model +
    " · " +
    percent(c.util) +
    " · " +
    cardmem(c)
  );
}
function list() {
  let nodes = [...snapshot.nodes],
    mode = $("sort").value;
  nodes.sort(
    (a, b) =>
      (mode === "gpu" ? idle(b) - idle(a) : 0) ||
      (mode !== "name" ? (a.cpu ?? Infinity) - (b.cpu ?? Infinity) : 0) ||
      a.name.localeCompare(b.name),
  );
  return nodes;
}
function showRow(node) {
  $("dname").textContent = node.name;
  $("dnote").textContent =
    "CPU " +
    percent(node.cpu) +
    "　·　" +
    time(node.time) +
    " 采样" +
    (node.error ? "　·　" + node.error : "");
  $("drows").innerHTML =
    node.cards
      .map(
        (c) =>
          "<tr><td>" +
          chip(c) +
          "</td><td>" +
          escapeHTML(c.model) +
          "</td><td>" +
          percent(c.util) +
          "</td><td>" +
          cardmem(c) +
          "</td></tr>",
      )
      .join("") ||
    '<tr><td colspan="4" class="empty">本轮未读到卡数据</td></tr>';
  $("drawer").showModal();
}
function chip(c) {
  return (
    '<span class="chip ' +
    (free(c) ? "" : known(c) ? "busy" : "unknown") +
    '" title="' +
    escapeHTML(cardInfo(c)) +
    '">' +
    c.id +
    "</span>"
  );
}
function render() {
  let all = list(),
    cards = all.flatMap((n) => n.cards),
    query = $("search").value.trim().toLowerCase(),
    f = $("filter").value;
  $("idle").innerHTML = cards.length
    ? cards.filter(free).length + "<small> / " + cards.length + " 张</small>"
    : "—";
  $("available").innerHTML = all.length
    ? all.filter((n) => idle(n) > 0).length +
      "<small> / " +
      all.length +
      " 台</small>"
    : "—";
  $("bars").replaceChildren(
    ...all.map((n) => {
      let b = document.createElement("button");
      b.className = "bar";
      b.title = n.name + " · " + idle(n) + "/" + n.cards.length + " 张空闲";
      b.setAttribute("aria-label", b.title);
      let i = document.createElement("i");
      i.style.height =
        (n.cards.length ? (idle(n) / n.cards.length) * 100 : 0) + "%";
      b.append(i);
      b.onclick = () => showRow(n);
      return b;
    }),
  );
  let nodes = all.filter(
    (n) =>
      f === "all" ||
      (f === "free"
        ? idle(n) > 0
        : n.cards.length > 0 && idle(n) === n.cards.length),
  );
  let matching = (n, c) =>
    !query ||
    n.name.toLowerCase().includes(query) ||
    (c && ("#" + c.id === query || String(c.id) === query));
  let headers = detail
    ? ["节点", "卡号", "型号", "MUSA 利用率", "显存已用 / 总量"]
    : ["节点", "空闲卡", "MUSA 卡号", "CPU 占用", "采样时间"];
  $("head").innerHTML =
    "<tr>" +
    headers
      .map(
        (h, i) =>
          '<th class="' +
          (i === 4 && !detail ? "stampcol" : "") +
          '">' +
          h +
          "</th>",
      )
      .join("") +
    "</tr>";
  let lines = [];
  for (const n of nodes) {
    let name = escapeHTML(n.name);
    let row = (items) =>
      '<tr tabindex="0" data-name="' + name + '">' + items + "</tr>";
    if (detail) {
      for (const c of n.cards) {
        if (!matching(n, c) || (f === "free" && !free(c))) continue;
        lines.push(
          row(
            '<td class="name">' +
              name +
              "</td><td>" +
              chip(c) +
              "</td><td>" +
              escapeHTML(c.model) +
              "</td><td>" +
              percent(c.util) +
              "</td><td>" +
              cardmem(c) +
              "</td>",
          ),
        );
      }
    } else if (matching(n, null) || n.cards.some((c) => matching(n, c))) {
      lines.push(
        row(
          '<td class="name">' +
            name +
            '</td><td class="count">' +
            (n.cards.length ? idle(n) + " / " + n.cards.length : "—") +
            '</td><td><span class="cards">' +
            (n.cards.map(chip).join("") || escapeHTML(n.error || "未读到")) +
            '</span></td><td><span class="cpu"><span class="track"><i style="width:' +
            Math.min(100, n.cpu ?? 0) +
            '%"></i></span>' +
            percent(n.cpu) +
            '</span></td><td class="stamp stampcol">' +
            time(n.time) +
            "</td>",
        ),
      );
    }
  }
  $("n").textContent = lines.length;
  $("rows").innerHTML =
    lines.join("") ||
    '<tr><td colspan="5" class="empty">没有符合条件的结果</td></tr>';
}
function view(d) {
  detail = d;
  $("title").textContent = d ? "逐卡明细" : "节点总览";
  $("listTitle").textContent = d ? "MUSA 卡列表" : "选机列表";
  $("overview").classList.toggle("on", !d);
  $("detailNav").classList.toggle("on", d);
  render();
  document.querySelector("main").scrollTop = 0;
}
$("overview").onclick = () => view(false);
$("detailNav").onclick = () => view(true);
$("filter").onchange = $("sort").onchange = $("search").oninput = render;
function pick(e) {
  let r = e.target.closest("tr[data-name]");
  if (r) showRow(snapshot.nodes.find((n) => n.name === r.dataset.name));
}
$("rows").onclick = pick;
$("rows").onkeydown = (e) => {
  if (e.key === "Enter") pick(e);
};
$("close").onclick = () => $("drawer").close();
let completedSnapshot = null,
  completedLabel = "",
  streaming = false;
function setStatus(text, busy = false) {
  if (!busy && streaming && completedSnapshot) {
    streaming = false;
    snapshot = completedSnapshot;
    $("updated").textContent = completedLabel;
    render();
  }
  $("notice").textContent = text;
  $("notice").classList.toggle("hidden", !text);
  $("refresh").disabled = busy;
  $("refresh").innerHTML = icon("refresh") + (busy ? "正在采样" : "刷新采样");
}
function showSample(event) {
  if (event.completed === 1) {
    snapshot = { nodes: [] };
    streaming = true;
  }
  snapshot.nodes.push(event.node);
  $("updated").textContent =
    "本轮已返回 " + event.completed + " / " + event.total + " 台";
  setStatus("正在刷新 · 列表显示本轮已返回的节点", true);
  render();
}
function loadData(data, cached) {
  streaming = false;
  completedSnapshot = snapshot = data;
  completedLabel =
    (cached ? "本地快照" : "本轮采样") +
    "　·　" +
    new Date(data.time).toLocaleString("zh-CN", { hour12: false });
  $("updated").textContent = completedLabel;
  setStatus("");
  render();
}

let profile = null;
const bridge = (message) =>
  window.webkit.messageHandlers.monitor.postMessage(message);
function toggleMode() {
  let menu = $("mode").value === "menu";
  $("menuFields").hidden = !menu;
  $("modehelp").textContent = menu
    ? "每行填一个设备名。支持英文 Group list、Device list、Account list 菜单和常见 Bash 命令提示符。"
    : "每行填一个 Linux 节点的 SSH 别名或 user@host。节点使用已有 SSH 密钥或代理，首次连接前请核对并登记节点主机指纹。";
}
function editProfile() {
  $("mode").value = profile?.mode || "jump";
  for (let k of ["host", "group", "account"]) $(k).value = profile?.[k] || "";
  $("nodes").value = (profile?.nodes || []).join("\n");
  $("formerr").textContent = "";
  toggleMode();
  $("setup").showModal();
}
function configure(p) {
  profile = p;
  $("gateway").textContent = p?.host || "尚未配置";
  $("disconnect").disabled = !p;
  if (!p) {
    $("updated").textContent = "添加堡垒机和节点以开始采样";
    render();
    editProfile();
  } else if (!snapshot.nodes.length)
    $("updated").textContent = "点击刷新采样以连接";
}
function settingsError(message) {
  $("formerr").textContent = message;
}
function savedProfile(p, changed) {
  if (changed) {
    completedSnapshot = null;
    streaming = false;
    snapshot = { nodes: [] };
    render();
  }
  configure(p);
  $("setup").close();
  $("refresh").click();
}
$("configform").onsubmit = (e) => {
  e.preventDefault();
  bridge({
    action: "save",
    profile: {
      mode: $("mode").value,
      host: $("host").value.trim(),
      group: $("group").value.trim(),
      account: $("account").value.trim(),
      nodes: $("nodes")
        .value.split(/[,\s]+/)
        .filter(Boolean),
    },
  });
};
$("settings").onclick = editProfile;
$("mode").onchange = toggleMode;
$("cancelSetup").onclick = () => $("setup").close();
$("disconnect").onclick = () => bridge("disconnect");
$("refresh").onclick = () => {
  if (!profile) {
    editProfile();
    return;
  }
  setStatus("正在连接堡垒机…", true);
  bridge("refresh");
};
setStatus("");
bridge("ready");
