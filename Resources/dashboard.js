const $ = (x) => document.getElementById(x);
let snapshot = { nodes: [] };
let activeView = "overview";
let markedNames = new Set();
let workerNotes = new Map(), refreshingWorker = null;
let cardFilter = "all",
  selectedNode = null,
  demo = false,
  cachedView = false;
function matchesCapacity(node) {
  if (cardFilter === "all") return true;
  if (cardFilter === "full") return node.allFree;
  return idle(node) >= (cardFilter === "free" ? 1 : Number(cardFilter));
}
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
  markedNav: '<path d="m12 2.8 2.8 5.7 6.3.9-4.55 4.45 1.07 6.25L12 17.15l-5.62 2.95 1.07-6.25L2.9 9.4l6.3-.9Z"/>',
  note: '<path d="m15.5 5.5 3 3M4 20l4.5-1 12-12a2.1 2.1 0 0 0-3-3l-12 12L4 20Z" stroke-linejoin="round"/>',
};
const icon = (k) =>
  '<svg aria-hidden="true" class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8">' +
  icons[k] +
  "</svg>";
const viewTitles = { overview: "节点总览", markedNav: "已标记", detailNav: "逐卡明细" };
for (const [id, label] of Object.entries(viewTitles)) {
  $(id).innerHTML = icon(id) + "<span>" + label + "</span>";
  $(id).title = label;
  $(id).setAttribute("aria-label", label);
  $(id).onclick = () => view(id);
}
$("markedNav").insertAdjacentHTML("beforeend", '<span class="nav-count" id="markedCount"></span>');
function toggleMark(name) {
  const marked = !markedNames.has(name);
  if (marked) markedNames.add(name);
  else markedNames.delete(name);
  bridge({ action: "setMark", name, marked });
  render();
  if ($("drawer").open) updateDetailMark();
}
function markButton(name) {
  const marked = markedNames.has(name);
  const hint = escapeHTML((marked ? "取消标记 " : "标记并置顶 ") + name);
  return '<button type="button" class="mark-button" data-mark="' + escapeHTML(name) +
    '" title="' + hint + '" aria-label="' + hint + '" aria-pressed="' + marked + '">' + icon("markedNav") + '</button>';
}
function updateDetailMark() {
  const marked = markedNames.has(selectedNode.name);
  $("drawerMark").textContent = marked ? "★ 已标记" : "☆ 标记并置顶";
  $("drawerMark").setAttribute("aria-pressed", String(marked));
}
function noteButton(name) {
  const hasNote = workerNotes.has(name);
  const hint = escapeHTML((hasNote ? "编辑备注 · " : "添加备注 · ") + name);
  return '<button type="button" class="mark-button note-button' + (hasNote ? ' has-note' : '') +
    '" data-note="' + escapeHTML(name) + '" title="' + hint + '" aria-label="' + hint + '">' + icon("note") + '</button>';
}
function refreshButton(name) {
  const safeName = escapeHTML(name), hint = "只刷新 " + safeName;
  return '<button type="button" class="mark-button row-refresh" data-refresh="' + safeName + '" title="' + hint +
    '" aria-label="' + hint + '" aria-busy="' + (refreshingWorker === name) + '"' +
    ($("refresh").disabled ? ' disabled' : '') + '>' + icon("refresh") + '</button>';
}
function editNote(name) {
  $("noteWorker").textContent = name;
  $("noteText").value = workerNotes.get(name) ?? "";
  $("noteEditor").showModal();
  $("noteText").focus();
}
$("drawerNote").onclick = () => editNote(selectedNode.name);
$("cancelNote").onclick = () => $("noteEditor").close();
$("noteForm").onsubmit = event => {
  event.preventDefault();
  const name = $("noteWorker").textContent, note = $("noteText").value.trim();
  if (note) workerNotes.set(name, note);
  else workerNotes.delete(name);
  bridge({action: "setNote", name, note});
  $("noteEditor").close();
  if ($("drawer").open) updateDetailNote();
  render();
};
$("noteEditor").onclose = () => {
  const name = $("noteWorker").textContent;
  const opener = $("drawer").open ? $("drawerNote") :
    Array.from($("rows").querySelectorAll("[data-note]")).find(b => b.dataset.note === name);
  opener?.focus({preventScroll: true});
};
function updateDetailNote() {
  const note = workerNotes.get(selectedNode.name);
  $("detailMemo").textContent = note ?? "";
  $("detailMemo").hidden = !note;
  $("drawerNote").textContent = note ? "编辑备注" : "添加备注";
}
$("drawerMark").onclick = () => toggleMark(selectedNode.name);
const known = (c) => c.util != null && c.used != null,
  free = (c) => (c.vendor !== "Ascend" || c.healthy === true) && known(c) && c.util === 0 && c.used === 0,
  idle = (n) => n.cards.filter(free).length,
  percent = (x) => (x == null ? "—" : x.toFixed(1) + "%"),
  time = (x) =>
    x ? new Date(x).toLocaleTimeString("zh-CN", { hour12: false }) : "—";
const gib = (mib) => mib == null ? "—" :
  (mib / 1024).toLocaleString("zh-CN", { maximumFractionDigits: 3 });
const vendorLabel = vendor => vendor === "Ascend" ? "华为昇腾" : vendor;
const cardmem = (c) => c.vendor === "Ascend" ?
  (c.used ?? "—") + " / " + (c.total ?? "—") + " MB" : c.used == null && c.total == null ? "—" :
  gib(c.used) + " / " + gib(c.total) + " GiB";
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
function vendorGroups(node) {
  const groups = new Map();
  for (const c of node.cards) {
    const vendor = c.vendor ?? "MUSA"; // Snapshots through v0.3 only contain MUSA cards.
    if (!groups.has(vendor)) groups.set(vendor, []);
    groups.get(vendor).push(c);
  }
  for (const vendor of node.gpuErrors || [])
    if (!groups.has(vendor)) groups.set(vendor, []);
  if (!groups.size) groups.set("", []);
  const allFree = !node.gpuErrors?.length && node.cards.length > 0 && node.cards.every(free);
  return Array.from(groups, ([vendor, cards]) => ({
    ...node, vendor, cards, allFree,
    error: node.gpuDiagnostics?.[vendor] || (vendor && !cards.length ? vendor + " 采样未返回卡数据" : node.error),
  }));
}
function missingNode(name) {
  const error = streaming ? "等待本轮采样" : completedSnapshot ? "本轮未返回此节点" : "暂无采样";
  return {name, cards: [], cpu: null, time: null, error};
}
function list() {
  const watching = activeView === "markedNav";
  const vendor = watching ? "all" : $("vendor").value;
  let hosts = snapshot.nodes;
  if (watching) {
    const byName = new Map(hosts.map(n => [n.name, n]));
    hosts = Array.from(markedNames, name => byName.get(name) ?? missingNode(name));
  }
  let nodes = hosts.flatMap(vendorGroups).filter(n => vendor === "all" || n.vendor === vendor),
    mode = $("sort").value;
  nodes.sort(
    (a, b) =>
      Number(markedNames.has(b.name)) - Number(markedNames.has(a.name)) ||
      (mode === "gpu" ? idle(b) - idle(a) : 0) ||
      (mode !== "name" ? (a.cpu ?? Infinity) - (b.cpu ?? Infinity) : 0) ||
      a.name.localeCompare(b.name),
  );
  return nodes;
}
function memorySize(kib) {
  if (kib == null) return "—";
  if (kib === 0) return "0 MiB";
  if (kib < 1024) return kib + " KiB";
  const gib = kib >= 1024 * 1024;
  return (kib / (gib ? 1024 * 1024 : 1024)).toLocaleString("zh-CN", {
    maximumFractionDigits: 1,
  }) + (gib ? " GiB" : " MiB");
}
function formatUptime(seconds) {
  if (seconds == null) return "—";
  const minutes = Math.floor(seconds / 60);
  const hours = Math.floor(minutes / 60);
  if (hours >= 24) return Math.floor(hours / 24) + " 天 " + hours % 24 + " 小时";
  return hours ? hours + " 小时 " + minutes % 60 + " 分钟" : minutes + " 分钟";
}
function renderCores() {
  const cores = selectedNode?.system?.cores || [];
  const container = $("coreList");
  container.replaceChildren();
  if (!$("coreDetails").open) return;
  if (!cores.length) {
    container.textContent = "本次采样没有逐核数据";
    return;
  }
  const items = document.createDocumentFragment();
  for (const core of cores) {
    const cell = document.createElement("div");
    const label = document.createElement("span");
    label.textContent = "CPU " + core.id;
    const value = document.createElement("b");
    value.textContent = percent(core.busy);
    cell.append(label, value);
    if (core.busy != null) {
      const meter = document.createElement("meter");
      meter.max = 100;
      meter.value = core.busy;
      meter.setAttribute("aria-label", label.textContent + " 占用率");
      cell.append(meter);
    }
    items.append(cell);
  }
  container.append(items);
}
function renderSystem(node) {
  const { memory, swap, cores, processes, load, uptime } = node.system || {};
  $("sysCPU").textContent = percent(node.cpu);
  $("sysCount").textContent = cores?.length ? cores.length + " 个逻辑 CPU" : "逐核读数缺失";
  $("sysAvailable").textContent = memorySize(memory?.availableKiB);
  $("sysTotal").textContent = "物理内存共 " + memorySize(memory?.totalKiB);
  $("sysLoad").textContent = load ? load.map(n => n.toFixed(2)).join(" / ") : "—";
  $("sysSwap").textContent = swap?.totalKiB === 0 ? "未启用" :
    memorySize(swap ? swap.totalKiB - swap.freeKiB : null);
  $("sysSwapTotal").textContent = "交换空间共 " + memorySize(swap?.totalKiB);
  $("sysUptime").textContent = "已运行 " + formatUptime(uptime);
  const rows = $("procRows");
  rows.replaceChildren();
  for (const p of processes || []) {
    const row = rows.insertRow();
    for (const value of [p.name, p.pid, p.state, percent(p.cpu), memorySize(p.rssKiB)])
      row.insertCell().textContent = value;
  }
  if (!rows.children.length) {
    const cell = rows.insertRow().insertCell();
    cell.colSpan = 5;
    cell.className = "empty";
    cell.textContent = "本次采样没有进程数据";
  }
  renderCores();
}
function showPanel(system) {
  $("cardPanel").hidden = system;
  $("systemPanel").hidden = !system;
  $("seeCards").setAttribute("aria-pressed", String(!system));
  $("seeSystem").setAttribute("aria-pressed", String(system));
  if (system) renderSystem(selectedNode);
}
$("seeCards").onclick = () => showPanel(false);
$("seeSystem").onclick = () => showPanel(true);
$("coreDetails").ontoggle = renderCores;
function renderHardware() {
  const card = selectedNode?.cards[$("hardwareCard").selectedIndex];
  const panel = $("hardwareData");
  panel.replaceChildren();
  if (!card) return;
  const unit = (value, suffix) => value == null ? null : value + " " + suffix;
  function metrics(items) {
    const dl = document.createElement("dl");
    dl.className = "hardware-metrics";
    for (const [label, value] of items) {
      const cell = document.createElement("div");
      const dt = document.createElement("dt");
      const dd = document.createElement("dd");
      dt.textContent = label;
      dd.textContent = value ?? "—";
      cell.append(dt, dd);
      dl.append(cell);
    }
    panel.append(dl);
  }
  if (card.vendor === "Ascend") {
    for (const chip of card.chips || []) {
      const title = document.createElement("h4");
      title.textContent = "NPU " + card.id + " · 芯片 " + (chip.chip ?? "—") +
        (chip.device == null ? "" : " · " + (chip.deviceLabel || "设备") + " " + chip.device);
      panel.append(title);
      metrics([["健康状态", chip.health], ["AI Core 占用", percent(chip.util)],
        [chip.memoryType || "设备内存", cardmem({...chip, vendor: "Ascend"})],
        ["温度", unit(chip.temp, "°C")], ["功耗", unit(chip.watts, "W")], ["PCI 总线", chip.bus]]);
    }
  } else {
    metrics([["温度", unit(card.temp, "°C")], ["功耗", unit(card.watts, "W")],
      ["计算单元频率", unit(card.clock, "MHz")], ["PCI 总线", card.bus],
      ["驱动版本", card.driver], ["PCIe 链路宽度", card.link]]);
  }
}
$("hardwareCard").onchange = renderHardware;
function showRow(node) {
  const opening = !$("drawer").open;
  const sameGroup = !opening && selectedNode?.name === node.name && selectedNode.vendor === node.vendor;
  const select = $("hardwareCard"), previous = sameGroup ? select.value : null;
  selectedNode = node;
  updateDetailMark();
  updateDetailNote();
  select.replaceChildren(...node.cards.map(c => new Option(
    (node.vendor === "Ascend" ? "NPU " : "卡 ") + c.id + " · " + c.model, String(c.id))));
  if (previous != null && node.cards.some(c => String(c.id) === previous)) select.value = previous;
  $("hardware").hidden = !node.cards.length;
  renderHardware();
  $("copyStatus").textContent = "";
  $("copyCards").disabled = !idle(node);
  $("dname").textContent = node.name;
  $("dnote").textContent =
    (node.vendor ? vendorLabel(node.vendor) + "　·　" : "") + "CPU " +
    percent(node.cpu) +
    (node.time ? "　·　" + time(node.time) + " 采样" : "") +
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
  if (opening) {
    $("coreDetails").open = false;
    showPanel(false);
    $("drawer").showModal();
    $("drawer").scrollTop = 0;
  } else if (!$("systemPanel").hidden) renderSystem(node);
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
  const watching = activeView === "markedNav", detail = activeView === "detailNav";
  $("markedCount").textContent = markedNames.size;
  let all = list(),
    cards = all.flatMap((n) => n.cards),
    query = watching ? "" : $("search").value.trim().toLowerCase(),
    f = cardFilter;
  $("idle").innerHTML = cards.length
    ? cards.filter(free).length + "<small> / " + cards.length + " 张</small>"
    : "—";
  $("available").innerHTML = all.length
    ? new Set(all.filter((n) => idle(n) > 0).map(n => n.name)).size +
      "<small> / " +
      new Set(all.map(n => n.name)).size +
      " 台</small>"
    : "—";
  let nodes = watching ? all : all.filter(matchesCapacity);
  let matching = (n, c) =>
    !query ||
    n.name.toLowerCase().includes(query) ||
    (c && ("#" + c.id === query || String(c.id) === query));
  const candidates = nodes.filter(
    (n) =>
      idle(n) > 0 && (matching(n, null) || n.cards.some((c) => matching(n, c))),
  );
  candidates.sort(
    (a, b) =>
      idle(b) - idle(a) ||
      (a.cpu ?? Infinity) - (b.cpu ?? Infinity) ||
      a.name.localeCompare(b.name),
  );
  const best = candidates[0];
  $("pickLabel").textContent = snapshot.updatedWorker ? "按各节点最近读数推荐" : cachedView
    ? "上次采样的候选节点"
    : demo
      ? "演示候选节点"
      : "本轮候选节点";
  $("bestNode").textContent = best
    ? best.name + "  ›"
    : snapshot.nodes.length
      ? "暂无匹配节点"
      : "等待读数";
  $("bestNode").disabled = !best;
  $("bestNode").onclick = best ? () => showRow(best) : null;
  $("bestInfo").textContent = best
    ? vendorLabel(best.vendor) + " 空闲卡号 " +
      best.cards
        .filter(free)
        .map((c) => c.id)
        .join(", ") +
      "  ·  CPU " +
      percent(best.cpu)
    : snapshot.nodes.length
      ? "可调整厂商、卡数或刷新后再看。"
      : "刷新后会优先列出空闲卡较多的机器。";
  let headers = detail
    ? ["节点 / 厂商", "卡号", "型号", "计算占用", "设备内存已用 / 总量"]
    : ["节点 / 厂商", "空闲卡", "卡号", "CPU 占用", "采样时间"];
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
    const vendor = escapeHTML(n.vendor);
    const partial = n.cards.length && n.gpuDiagnostics?.[n.vendor]
      ? ' · 部分读数缺失' : '';
    const label = name + (vendor ? '<small class="vendor-label">' + escapeHTML(vendorLabel(n.vendor)) + partial + '</small>' : '');
    let row = (items) =>
      '<tr tabindex="0" data-name="' + name + '" data-vendor="' + vendor + '">' + items + "</tr>";
    if (detail) {
      for (const c of n.cards) {
        if (!matching(n, c) || (f !== "all" && !free(c))) continue;
        lines.push(
          row(
            '<td class="name">' +
              label +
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
      const note = escapeHTML(workerNotes.get(n.name) ?? "");
      const memo = note ? '<span class="worker-note" title="' + note + '">' + note + '</span>' : '';
      lines.push(
        row(
          '<td class="name"><div class="node-cell">' + markButton(n.name) + noteButton(n.name) + refreshButton(n.name) + '<span>' +
            label + memo +
            '</span></div></td><td class="count">' +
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
  $("n").textContent = watching ? markedNames.size : lines.length;
  $("rows").innerHTML =
    lines.join("") ||
    '<tr><td colspan="5" class="empty">' + (watching
      ? '在「节点总览」点节点名旁的 ☆，就能在这里查看它的运行情况。'
      : '没有符合条件的结果') + '</td></tr>';
}
function view(id) {
  activeView = id;
  const watching = id === "markedNav";
  $("title").textContent = viewTitles[id];
  $("listTitle").textContent = watching ? "关注的节点" : id === "detailNav" ? "加速卡列表" : "选机列表";
  if (!profile && !demo) $("title").textContent = "连接节点雷达";
  for (const nav of Object.keys(viewTitles)) $(nav).classList.toggle("on", id === nav);
  for (const el of [document.querySelector(".hero"), $("capacity"), $("vendor"), $("search")]) el.hidden = watching;
  render();
  document.querySelector("main").scrollTop = 0;
}
$("vendor").onchange = $("sort").onchange = $("search").oninput = render;
$("capacity").onclick = (event) => {
  const pick = event.target.closest("button[data-count]");
  if (!pick) return;
  cardFilter = pick.dataset.count;
  for (const b of $("capacity").querySelectorAll("button"))
    b.setAttribute("aria-pressed", String(b === pick));
  render();
};
$("copyName").onclick = () =>
  copySelection(selectedNode?.hostname ?? selectedNode?.name);
$("copyCards").onclick = () =>
  copySelection(
    selectedNode?.cards
      .filter(free)
      .map((c) => c.id)
      .join(","),
  );
function copySelection(text) {
  if (text) bridge({ action: "copy", value: text });
}
function pick(e) {
  const edit = e.target.closest("[data-note]");
  if (edit) { editNote(edit.dataset.note); return; }
  const refresh = e.target.closest("[data-refresh]");
  if (refresh) {
    if ($("refresh").disabled) return;
    const name = refresh.dataset.refresh;
    if (demo) {
      const node = snapshot.nodes.find(n => n.name === name);
      if (node) node.time = new Date().toISOString();
      setStatus("离线演示 · 已刷新 " + name);
      render();
      return;
    }
    refreshingWorker = name;
    setStatus("正在刷新 " + name, true);
    bridge({action:"refreshOne", name});
    return;
  }
  const button = e.target.closest("[data-mark]");
  if (button) {
    const name = button.dataset.mark;
    const vendor = button.closest("tr").dataset.vendor;
    toggleMark(name);
    const buttons = Array.from($("rows").querySelectorAll("[data-mark]"));
    const next = buttons.find(b => b.dataset.mark === name && b.closest("tr").dataset.vendor === vendor);
    (next ?? buttons[0] ?? $("markedNav")).focus({preventScroll: true});
    return;
  }
  let r = e.target.closest("tr[data-name]");
  if (r) {
    const node = snapshot.nodes.find(n => n.name === r.dataset.name) ?? missingNode(r.dataset.name);
    const group = node && vendorGroups(node).find(n => n.vendor === r.dataset.vendor);
    if (group) showRow(group);
  }
}
$("rows").onclick = pick;
$("rows").onkeydown = (e) => {
  if (e.key === "Enter" && e.target.matches("tr[data-name]")) pick(e);
};
$("close").onclick = () => $("drawer").close();
let completedSnapshot = null,
  completedLabel = "",
  streaming = false;
function refreshOpenNode() {
  if (!$("drawer").open || !selectedNode) return;
  const node = snapshot.nodes.find(n => n.name === selectedNode.name) ?? missingNode(selectedNode.name);
  const groups = vendorGroups(node);
  const group = groups.find(n => n.vendor === selectedNode.vendor);
  showRow(group ?? (!selectedNode.vendor ? groups[0] : {
    ...node, cards: [], vendor: selectedNode.vendor, error: node.error || "本轮未读到该厂商的卡数据",
  }));
}
function setStatus(text, busy = false) {
  if (!busy && streaming) {
    streaming = false;
    snapshot = completedSnapshot || { nodes: [] };
    cachedView = !!completedSnapshot;
    $("updated").textContent = completedSnapshot
      ? "上次完成的采样 · " +
        (completedSnapshot.time ? new Date(completedSnapshot.time).toLocaleString("zh-CN", {
          hour12: false,
        }) : "各节点采样时间见列表")
      : "采样已停止 · 可重新刷新";
    refreshOpenNode();
    render();
  }
  $("notice").textContent = text;
  $("notice").classList.toggle("hidden", !text);
  $("refresh").disabled = busy;
  $("forgetPassword").disabled = busy;
  if (!busy) refreshingWorker = null;
  for (const button of $("rows").querySelectorAll("[data-refresh]")) {
    button.disabled = busy;
    button.setAttribute("aria-busy", String(button.dataset.refresh === refreshingWorker));
  }
  $("refresh").innerHTML =
    icon("refresh") + (busy && !refreshingWorker ? "正在采样" : demo ? "连接我的节点" : "刷新采样");
}
function showSample(event) {
  if (event.completed === 1) {
    cachedView = false;
    snapshot = { nodes: [] };
    streaming = true;
  }
  snapshot.nodes.push(event.node);
  if (event.completed === 1 || selectedNode?.name === event.node.name) refreshOpenNode();
  $("updated").textContent =
    "本轮已返回 " + event.completed + " / " + event.total + " 台";
  setStatus("正在刷新 · 列表显示本轮已返回的节点", true);
  render();
}
function loadData(data, cached) {
  cachedView = cached;
  streaming = false;
  completedSnapshot = snapshot = data;
  completedLabel = data.time ?
    (data.updatedWorker ? "上次全量采样" : cached ? "上次采样 · 刷新可查看当前占用" : "本轮采样") +
    "　·　" +
    new Date(data.time).toLocaleString("zh-CN", { hour12: false }) : "各节点采样时间见列表";
  $("updated").textContent = completedLabel;
  refreshOpenNode();
  setStatus(data.updatedWorker && !cached ? "已刷新 " + data.updatedWorker : "");
  render();
}

let profile = null;
const bridge = (message) =>
  window.webkit.messageHandlers.monitor.postMessage(message);
let inventoryFile = "";
function inventoryChosen(path) {
  inventoryFile = path;
  $("inventoryPath").textContent = path || "尚未选择文件";
  $("formerr").textContent = "";
}
function toggleMode() {
  const mode = $("mode").value;
  const menu = mode === "menu";
  const scoped = menu || mode === "jump";
  const all = $("scope").value === "all";
  $("scopeLabel").hidden = $("scope").hidden = !scoped;
  $("manualFields").hidden = !scoped || all;
  $("nodes").required = scoped && !all;
  $("fileFields").hidden = mode !== "jump" || !all;
  $("menuFields").hidden = !menu;
  $("menuFields").open =
    menu && (!all || !!$("group").value || !!$("account").value);
  $("group").required = menu && !all;
  $("group").placeholder = all ? "留空读取所有可见项目组" : "完整的项目组名称";
  $("modehelp").hidden = !scoped;
  if (!scoped) return;
  $("modehelp").textContent = menu
    ? all
      ? "每次刷新都会读取授权设备菜单，包含分页里的节点。限定项目组或指定登录账号时，展开下方选项。"
      : "填写项目组和想看的设备名。"
    : all
      ? "标准 SSH 跳板没有统一的设备目录。选择已有的 UTF-8 节点清单，每行一个 SSH 别名或 user@host，刷新时自动重读。"
      : "每行填一个 SSH 别名或 user@host。";
}
function savedHostInput() {
  return profile?.port ? "ssh -p " + profile.port + " " + profile.host : profile?.host || "";
}
function updatePasswordControl() {
  $("forgetPassword").hidden = !profile || $("host").value.trim() !== savedHostInput();
  $("passwordStatus").textContent = "";
}
function editProfile() {
  $("mode").value = profile?.mode || "auto";
  $("routeOptions").open = ["menu", "jump"].includes(profile?.mode);
  $("scope").value = profile?.scope || (["menu", "jump"].includes(profile?.mode) ? "manual" : "all");
  for (const k of ["group", "account"]) $(k).value = profile?.[k] || "";
  $("host").value = savedHostInput();
  updatePasswordControl();
  $("nodes").value = (profile?.nodes || []).join("\n");
  inventoryChosen(profile?.inventoryFile || "");
  toggleMode();
  $("setup").showModal();
}
function configure(p, marks = [], notes = {}) {
  profile = p;
  markedNames = new Set(marks);
  workerNotes = new Map(Object.entries(notes));
  $("markedCount").textContent = markedNames.size;
  $("gateway").textContent = p?.port
    ? p.host + " · " + p.port : p?.host || "尚未配置";
  $("disconnect").disabled = !p;
  demo = false;
  $("welcome").hidden = !!p;
  $("dashboard").hidden = !p;
  $("refresh").hidden = !p;
  $("detailNav").disabled = !p;
  $("markedNav").disabled = !p;
  if (!p) {
    $("updated").textContent = "首次使用";
    $("title").textContent = "连接节点雷达";
  } else if (!snapshot.nodes.length)
    $("updated").textContent = "点击刷新采样以连接";
  if (p) view(activeView);
}
function settingsError(message) {
  $("formerr").textContent = message;
}
function savedProfile(p, changed, marks, notes) {
  if (changed) {
    completedSnapshot = null;
    streaming = false;
    snapshot = { nodes: [] };
    $("search").value = "";
    $("sort").value = "gpu";
    $("vendor").value = "all";
    $("capacity").querySelector('[data-count="all"]').click();
  }
  configure(p, marks, notes);
  $("setup").close();
  $("refresh").click();
}
$("configform").onsubmit = (e) => {
  e.preventDefault();
  const mode = $("mode").value, host = $("host").value.trim();
  if (mode === "auto" || mode === "direct") {
    bridge({action: "save", profile: {mode, host}});
    return;
  }
  const all = $("scope").value === "all",
    menu = mode === "menu";
  if (all && !menu && !inventoryFile) {
    settingsError("请选择要观测的节点清单文件。");
    return;
  }
  bridge({
    action: "save",
    profile: {
      mode, host,
      group: $("group").value.trim(),
      account: $("account").value.trim(),
      scope: $("scope").value,
      inventoryFile: !menu && all ? inventoryFile : "",
      nodes: all
        ? []
        : $("nodes")
            .value.split(/[,\s]+/)
            .filter(Boolean),
    },
  });
};
$("connectFirst").onclick = editProfile;
$("tryDemo").onclick = () => {
  demo = true;
  $("gateway").textContent = "离线演示";
  $("disconnect").disabled = true;
  cachedView = false;
  const stamp = new Date().toISOString();
  const available = [8, 4, 6, 0, 1, 0, 4, 2],
    cpus = [3.2, 14.8, 5.6, 46.0, 22.1, 33.9, 16.1, 7.3];
  snapshot = {
    time: stamp,
    nodes: available.map((count, i) => ({
      name: "demo-gpu-" + String(i + 1).padStart(2, "0"),
      cpu: cpus[i],
      time: stamp,
      system: {
        cores: Array.from({ length: 32 }, (_, id) => ({
          id, busy: cpus[i] * (id % 4 + 1) / 2.5,
        })),
        memory: { totalKiB: 256 * 1048576, availableKiB: (202 - 15 * i) * 1048576 },
        swap: { totalKiB: 0, freeKiB: 0 },
        load: [0.98 + i, 1.15 + i, 1.42 + i],
        uptime: 834180 + 3600 * i,
        processes: ["python", "data-loader", "notebook", "monitor", "sshd"].map((name, j) => ({
          name, pid: 2400 + i * 100 + j, state: j === 1 ? "R" : "S",
          cpu: [72.4, 18.2, 2.6, 0.4, 0][j], rssKiB: [8300, 2200, 970, 86, 12][j] * 1024,
        })),
      },
      cards: Array.from({ length: 8 }, (_, id) => ({
        id,
        vendor: i === 2 ? "Ascend" : i % 2 ? "NVIDIA" : "MUSA",
        model: i === 2 ? "910B" : i % 2 ? "NVIDIA A100-SXM4-80GB" : "MTT GPU",
        temp: 38 + id, driver: i % 2 ? "560.0" : "5.3.0", bus: "0000:0" + id + ":00.0",
        watts: i % 2 ? 56 + id : null, clock: i % 2 ? 900 : null, link: i % 2 ? null : "16x(16x)",
        healthy: i === 2 ? true : undefined,
        chips: i === 2 ? [{chip:"0",device:String(id),health:"OK",temp:38+id,watts:62+id,
          bus:"0000:0" + id + ":00.0",util:id < count ? 0 : 74,used:id < count ? 0 : 32768,
          total:81920,memoryType:"HBM"}] : undefined,
        util: id < count ? 0 : 74,
        used: id < count ? 0 : 32768,
        total: 81920,
      })),
    })),
  };
  $("welcome").hidden = true;
  $("dashboard").hidden = false;
  $("refresh").hidden = false;
  $("detailNav").disabled = false;
  $("markedNav").disabled = false;
  $("updated").textContent = "离线演示 · 全部为模拟数据";
  $("refresh").textContent = "连接我的节点";
  view("overview");
};
$("settings").onclick = editProfile;
$("mode").onchange = () => {
  $("scope").value = $("mode").value === "jump" ? "manual" : "all";
  toggleMode();
};
$("scope").onchange = toggleMode;
$("chooseInventory").onclick = () => bridge("chooseInventory");
$("forgetPassword").onclick = () => bridge("forgetPassword");
$("host").oninput = updatePasswordControl;
$("cancelSetup").onclick = () => $("setup").close();
$("disconnect").onclick = () => bridge("disconnect");
$("refresh").onclick = () => {
  if (!profile) {
    editProfile();
    return;
  }
  setStatus("正在连接 " + profile.host + "…", true);
  bridge("refresh");
};
setStatus("");
bridge("ready");
