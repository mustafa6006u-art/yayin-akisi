# Yayin akisi sayfasini olusturur (GitHub Actions her gun calistirir).
# Kaynaklar: epgshare01.online (XMLTV) ve dsmart.com.tr (D-Smart)
# Cikti: site\index.html (veya TV_OUT ortam degiskenindeki yol)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$ua  = @{ 'User-Agent' = 'Mozilla/5.0' }
$tmp = Join-Path $env:TEMP 'tv-rehberi'
New-Item -ItemType Directory -Force $tmp | Out-Null
$out = if ($env:TV_OUT) { $env:TV_OUT } else { Join-Path $PSScriptRoot 'site\index.html' }
New-Item -ItemType Directory -Force (Split-Path -Parent $out) | Out-Null

# Kanal adi -> XMLTV kimlikleri (en dolu olani kullanilir)
$kanallar = [ordered]@{
  'FX'                        = @('FX.HD.tr','FX.tr')
  'Sinema TV'                 = @('SİNEMA.TV.HD.tr','SİNEMA.TV.tr')
  'Sinema TV 2'               = @('SİNEMA.2.HD.tr','SİNEMA.TV.2.HD.tr','SİNEMA.2.tr')
  'Sinema TV Aksiyon'         = @('SİNEMA.AKSİYON.HD.tr','SİNEMA.TV.AKSİYON.HD.tr','SİNEMA.AKSİYON.tr')
  'Sinema TV Aksiyon 2'       = @('SİNEMA.AKSİYON.2.HD.tr','SİNEMA.AKSİYON.2.tr')
  'Sinema TV Aile'            = @('SİNEMA.AİLE.HD.tr','SİNEMA.AİLE.tr')
  'Sinema TV Aile 2'          = @('SİNEMA.AİLE.2.HD.tr','SİNEMA.AİLE.2.tr')
  'Sinema TV Komedi'          = @('SİNEMA.KOMEDİ.HD.tr','SİNEMA.KOMEDİ.tr')
  'Sinema TV Komedi 2'        = @('SİNEMA.KOMEDİ.2.HD.tr','SİNEMA.KOMEDİ.2.tr')
  'Sinema TV 1001'            = @('SİNEMA.1001.HD.tr','SİNEMA.TV.1001.HD.tr','SİNEMA.1001.tr')
  'Sinema TV 1002'            = @('SİNEMA.1002.HD.tr','SİNEMA.1002.tr')
  'Film Screen International' = @('FILMSCREEN.INTERNATIONAL.tr')
}
# Kanal adi -> D-Smart'taki adi. Ilk ikisi yalnizca D-Smart'tan gelir; digerlerinde bosluklari doldurur.
$dsmartAsil = @('Dizi Smart Max', 'Movie Smart Türk')
$dsmart = [ordered]@{
  'Dizi Smart Max' = 'Dizi Smart Max'; 'Movie Smart Türk' = 'MovieSmart Türk'
  'FX' = 'FX'; 'Sinema TV' = 'Sinema TV'; 'Sinema TV 2' = 'Sinema TV 2'
  'Sinema TV Aksiyon' = 'Sinema TV Aksiyon'; 'Sinema TV Aksiyon 2' = 'Sinema TV Aksiyon 2'
  'Sinema TV Aile' = 'Sinema TV Aile'; 'Sinema TV Aile 2' = 'Sinema TV Aile 2'
  'Sinema TV Komedi' = 'Sinema TV Comedy'; 'Sinema TV Komedi 2' = 'Sinema TV Comedy 2'
  'Sinema TV 1001' = 'Sinema TV 1001'; 'Sinema TV 1002' = 'Sinema TV 1002'
  'Film Screen International' = 'FilmScreen'
}
$tr = [TimeSpan]::FromHours(3)   # Turkiye saati

function Get-GzText($url, $file) {
  Write-Host "Indiriliyor: $url"
  Invoke-WebRequest $url -OutFile $file -UseBasicParsing -TimeoutSec 120 -Headers $ua
  $in = [IO.File]::OpenRead($file)
  try {
    $gz = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
    (New-Object IO.StreamReader($gz, [Text.Encoding]::UTF8)).ReadToEnd()
  } finally { $in.Close() }
}
function ConvertFrom-XmltvTime([string]$s) {
  $dt = [datetime]::ParseExact($s.Substring(0,14), 'yyyyMMddHHmmss', $null)
  $off = 0
  if ($s.Length -ge 20) { $sign = if ($s[15] -eq '-') { -1 } else { 1 }; $off = $sign * ([int]$s.Substring(16,2) * 60 + [int]$s.Substring(18,2)) }
  (New-Object DateTimeOffset($dt, [TimeSpan]::FromMinutes($off))).ToUnixTimeMilliseconds()
}

$nowMs   = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$todayTr = New-Object DateTimeOffset([DateTimeOffset]::UtcNow.ToOffset($tr).Date, $tr)
$fromMs  = $todayTr.ToUnixTimeMilliseconds()
$toMs    = $todayTr.AddDays(2).AddHours(6).ToUnixTimeMilliseconds()

# ---- epgshare01 (XMLTV) ----
$wanted = @{}; foreach ($k in $kanallar.Keys) { foreach ($id in $kanallar[$k]) { $wanted[$id] = $true } }
$progs = @{}
foreach ($src in 'TR1','TR3') {
  try {
    $xml = New-Object Xml.XmlDocument; $xml.XmlResolver = $null
    $xml.LoadXml((Get-GzText "https://epgshare01.online/epgshare01/epg_ripper_$src.xml.gz" (Join-Path $tmp "$src.xml.gz")))
    foreach ($p in $xml.DocumentElement.SelectNodes('programme')) {
      $ch = $p.GetAttribute('channel'); if (-not $wanted.ContainsKey($ch)) { continue }
      $s = ConvertFrom-XmltvTime $p.GetAttribute('start'); $e = ConvertFrom-XmltvTime $p.GetAttribute('stop')
      if ($e -lt $fromMs -or $s -gt $toMs) { continue }
      $t = $p.SelectSingleNode('title'); $d = $p.SelectSingleNode('desc')
      $key = "$src|$ch"; if (-not $progs.ContainsKey($key)) { $progs[$key] = New-Object Collections.ArrayList }
      [void]$progs[$key].Add([ordered]@{ s = $s; e = $e; t = $(if ($t) { $t.InnerText.Trim() } else { '?' }); d = $(if ($d) { $d.InnerText.Trim() } else { '' }) })
    }
  } catch { Write-Warning "$src alinamadi: $($_.Exception.Message)" }
}

# ---- D-Smart: dun, bugun, yarin ----
# Tarih kismi guvenilmez, saat kismi (UTC) dogru: saat secilen gunun uzerine konur.
$ds = @{}; foreach ($k in $dsmart.Keys) { $ds[$k] = New-Object Collections.ArrayList }
foreach ($dayOffset in -1, 0, 1) {
  $base = $todayTr.AddDays($dayOffset); $gun = $base.ToString('yyyy-MM-dd')
  for ($page = 1; $page -le 3; $page++) {
    try {
      $url = "https://www.dsmart.com.tr/api/v1/public/epg/schedules?page=$page&limit=100&day=$gun"
      Write-Host "Indiriliyor: $url"
      $j = (Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 60 -Headers $ua).Content | ConvertFrom-Json
    } catch { Write-Warning "D-Smart alinamadi: $($_.Exception.Message)"; break }
    if (-not $j.data.channels) { break }
    foreach ($k in $dsmart.Keys) {
      $c = $j.data.channels | Where-Object { $_.channel_name -eq $dsmart[$k] } | Select-Object -First 1
      if (-not $c) { continue }
      $sch = @($c.schedule)
      $tods = @($sch | ForEach-Object { ([DateTimeOffset]::Parse($_.start_date)).ToOffset($tr).TimeOfDay.TotalMinutes })
      $prev = -1; $add = 0
      if ($tods.Count -gt 1 -and $tods[0] -ge 18*60 -and $tods[1] -lt $tods[0]) { $add = -1 }   # gece yarisindan once baslayan ilk program
      for ($i = 0; $i -lt $sch.Count; $i++) {
        $p = $sch[$i]; $tod = $tods[$i]
        if ($prev -ge 0 -and $tod -lt $prev) { $add++ }
        $prev = $tod
        $s = $base.AddDays($add).AddMinutes($tod)
        $dur = [TimeSpan]::Zero; [void][TimeSpan]::TryParse("$($p.duration)", [ref]$dur)
        if ($dur -le [TimeSpan]::Zero) { $dur = [TimeSpan]::FromHours(1) }
        $desc = (@($p.description, $p.year, $p.actor) | Where-Object { $_ -and "$_".Trim() }) -join ' · '
        [void]$ds[$k].Add([ordered]@{ s = $s.ToUnixTimeMilliseconds(); e = $s.Add($dur).ToUnixTimeMilliseconds(); t = "$($p.program_name)".Trim(); d = $desc })
      }
    }
    if ($page * 100 -ge [int]$j.data.total) { break }
  }
}
function Get-DsmartList($k) {
  $seen = @{}; $list = @()
  foreach ($p in ($ds[$k] | Sort-Object { $_.s })) { if (-not $seen.ContainsKey($p.s)) { $seen[$p.s] = $true; $list += $p } }
  for ($i = 0; $i -lt $list.Count - 1; $i++) { $list[$i].e = $list[$i+1].s }   # bitis = sonraki baslangic
  return ,@($list | Where-Object { $_.e -ge $fromMs -and $_.s -le $toMs })
}

# ---- Birlestir ----
$result = New-Object Collections.ArrayList
foreach ($k in $kanallar.Keys) {
  $best = $null
  foreach ($id in $kanallar[$k]) { foreach ($src in 'TR1','TR3') { $l = $progs["$src|$id"]; if ($l -and (-not $best -or $l.Count -gt $best.Count)) { $best = $l } } }
  $dsl = Get-DsmartList $k
  if ($best) {
    $list = @($best | Sort-Object { $_.s })
    $ek = @($dsl | Where-Object { $d = $_; -not ($list | Where-Object { [Math]::Min($_.e, $d.e) - [Math]::Max($_.s, $d.s) -gt 5*60000 }) })
    if ($ek.Count) {
      $list = @($list + $ek | Sort-Object { $_.s })
      for ($i = 0; $i -lt $list.Count - 1; $i++) { if ($list[$i].e -gt $list[$i+1].s) { $list[$i].e = $list[$i+1].s } }
    }
  } else { $list = $dsl }
  [void]$result.Add([ordered]@{ name = $k; progs = $list })
}
foreach ($k in $dsmartAsil) { [void]$result.Add([ordered]@{ name = $k; progs = (Get-DsmartList $k) }) }

$dolu = @($result | Where-Object { $_.progs.Count -gt 0 }).Count
foreach ($c in $result) { Write-Host ("{0,-28} {1,4} program" -f $c.name, $c.progs.Count) }
if ($dolu -lt 10) { throw "Yalnizca $dolu kanalda veri var; sayfa guncellenmedi." }

$json = (ConvertTo-Json -InputObject @{ generated = $nowMs; channels = $result } -Depth 6 -Compress) -replace '<', '<'

$sablon = @'
<!DOCTYPE html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#0f1115">
<title>Yayın Akışı</title>
<style>
  :root { --bg:#0f1115; --card:#181b22; --line:#262a33; --text:#e8eaed; --mute:#8b919c; --acc:#e5a50a; }
  * { box-sizing:border-box; }
  body { margin:0; font:15px/1.45 system-ui,"Segoe UI",Roboto,sans-serif; background:var(--bg); color:var(--text); }
  header { position:sticky; top:0; z-index:5; background:var(--bg); border-bottom:1px solid var(--line); padding:10px 14px; display:flex; flex-wrap:wrap; gap:10px; align-items:center; }
  h1 { font-size:18px; margin:0; }
  #clock { font-variant-numeric:tabular-nums; color:var(--acc); font-weight:600; }
  .tabs { margin-left:auto; display:flex; gap:6px; }
  .tabs button { background:var(--card); color:var(--text); border:1px solid var(--line); padding:8px 14px; border-radius:8px; font:inherit; min-height:40px; cursor:pointer; }
  .tabs button.on { background:var(--acc); color:#000; border-color:var(--acc); }
  #info { width:100%; color:var(--mute); font-size:12px; }
  main { padding:12px 14px 40px; max-width:1300px; margin:0 auto; }
  .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(290px,1fr)); gap:12px; }
  .card { background:var(--card); border:1px solid var(--line); border-radius:10px; padding:12px 14px; }
  .card h2 { font-size:15px; margin:0 0 8px; color:var(--acc); }
  .now .t { font-size:16px; font-weight:600; }
  .time { color:var(--mute); font-variant-numeric:tabular-nums; font-size:12px; }
  .bar { height:4px; background:var(--line); border-radius:2px; margin:6px 0 10px; overflow:hidden; }
  .bar i { display:block; height:100%; background:var(--acc); }
  .next { display:flex; gap:8px; padding:3px 0; border-top:1px solid var(--line); }
  .next .time { min-width:42px; padding-top:1px; }
  .empty { color:var(--mute); font-style:italic; }
  details { margin-top:6px; } summary { color:var(--mute); font-size:13px; padding:4px 0; cursor:pointer; }
  .full div { display:flex; gap:8px; padding:2px 0; } .full .past { opacity:.45; } .full .cur { color:var(--acc); font-weight:600; }
</style>
</head>
<body>
<header>
  <h1>📺 Yayın Akışı</h1>
  <span id="clock"></span>
  <div class="tabs">
    <button data-d="0" class="on">Bugün</button>
    <button data-d="1">Yarın</button>
  </div>
  <span id="info"></span>
</header>
<main id="app"></main>
<script>
{
const DATA = /*DATA*/null;
const DAY = 86400000, app = document.getElementById('app');
let dayOff = 0;
const hm = ms => new Date(ms).toLocaleTimeString('tr-TR', { hour:'2-digit', minute:'2-digit', timeZone:'Europe/Istanbul' });
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[c]));
// Gunler Turkiye saatine gore
function dayRange(off) { const TR = 3 * 3600000, s = Math.floor((Date.now() + TR) / DAY) * DAY - TR + off * DAY; return [s, s + DAY]; }
function render() {
  const now = Date.now(), [ds, de] = dayRange(dayOff);
  app.innerHTML = '<div class="grid">' + DATA.channels.map(ch => {
    const p = ch.progs;
    if (!p.length) return `<div class="card"><h2>${esc(ch.name)}</h2><div class="empty">Yayın akışı bulunamadı</div></div>`;
    let top = '', rest;
    if (dayOff === 0) {
      const cur = p.find(x => x.s <= now && x.e > now);
      if (cur) {
        const pct = Math.min(100, (now - cur.s) / (cur.e - cur.s) * 100);
        top = `<div class="now"><div class="time">ŞİMDİ · ${hm(cur.s)} – ${hm(cur.e)} · ${Math.round((cur.e - now) / 60000)} dk kaldı</div>
               <div class="t">${esc(cur.t)}</div><div class="bar"><i style="width:${pct}%"></i></div></div>`;
      } else top = '<div class="empty">Şu an bilgi yok</div>';
      rest = p.filter(x => x.s > now).slice(0, 4);
    } else rest = p.filter(x => x.s >= ds && x.s < de).slice(0, 5);
    const nexts = rest.map(x => `<div class="next"><span class="time">${hm(x.s)}</span><span>${esc(x.t)}</span></div>`).join('');
    const all = p.filter(x => x.e > ds && x.s < de).map(x =>
      `<div class="${x.e <= now ? 'past' : (x.s <= now ? 'cur' : '')}"><span class="time">${hm(x.s)}</span><span>${esc(x.t)}</span></div>`).join('');
    return `<div class="card"><h2>${esc(ch.name)}</h2>${top}${nexts || '<div class="empty">Sonraki program yok</div>'}
            <details><summary>Günün tüm akışı</summary><div class="full">${all || '<div class="empty">Veri yok</div>'}</div></details></div>`;
  }).join('') + '</div>';
  const age = (Date.now() - DATA.generated) / 3600000;
  document.getElementById('info').textContent = 'Son güncelleme: ' + new Date(DATA.generated).toLocaleString('tr-TR', { timeZone:'Europe/Istanbul' }) + (age > 26 ? ' — veri eski, sayfayı yenileyin' : '');
}
document.querySelectorAll('[data-d]').forEach(b => b.onclick = () => {
  dayOff = +b.dataset.d; document.querySelectorAll('[data-d]').forEach(o => o.classList.toggle('on', o === b)); render();
});
const tick = () => document.getElementById('clock').textContent = new Date().toLocaleTimeString('tr-TR', { hour:'2-digit', minute:'2-digit', timeZone:'Europe/Istanbul' });
tick(); setInterval(tick, 15000);
setInterval(() => { if (!document.querySelector('details[open]')) render(); }, 60000);
render();
}
</script>
</body>
</html>
'@
[IO.File]::WriteAllText($out, $sablon.Replace('/*DATA*/null', $json), (New-Object Text.UTF8Encoding($false)))
Write-Host "Hazir: $out"
