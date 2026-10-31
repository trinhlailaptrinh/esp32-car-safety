// Trang web giám sát: kết nối WiFi "XeAnToan-ESP32" rồi mở http://192.168.4.1
// Chỉ có trong bản dựng bật cờ: pio run -e web. Bản mặc định không phát WiFi.
#include "config.h"   // ENABLE_WEB: #ifndef trong config.h nhận -DENABLE_WEB=1, không có thì là 0
#if ENABLE_WEB
#include <WiFi.h>
#include <WebServer.h>
#include "web.h"
#include "state.h"
#include "mq9.h"
#include "ld2420.h"

static WebServer server(80);

static const char PAGE[] PROGMEM = R"HTML(<!doctype html>
<html lang="vi"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Xe An Toàn</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;background:#f2f4f7;color:#1d2939}
header{padding:14px 16px;background:#1d2939;color:#fff;font-weight:600}
main{padding:16px;max-width:520px;margin:auto}
#banner{padding:16px;border-radius:12px;font-size:1.2em;font-weight:700;text-align:center;margin-bottom:14px}
.ok{background:#d1fadf;color:#05603a}.warn{background:#fef0c7;color:#93370d}.bad{background:#fee4e2;color:#912018;animation:b 1s infinite}
@keyframes b{50%{opacity:.6}}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:10px}
.card{background:#fff;border-radius:12px;padding:12px}
.card small{color:#667085;display:block}.card b{font-size:1.4em}
button{width:100%;padding:12px;margin-top:10px;border:0;border-radius:10px;font-size:1em;background:#2e90fa;color:#fff}
button.sec{background:#475467}
</style></head><body>
<header>🚗 Hệ thống an toàn trên xe</header>
<main>
<div id="banner" class="ok">Đang tải…</div>
<div class="grid">
 <div class="card"><small>CO (ppm)</small><b id="co">-</b></div>
 <div class="card"><small>Khí cháy LPG/CH4 (ppm)</small><b id="fl">-</b></div>
 <div class="card"><small>Có người trên xe</small><b id="pr">-</b></div>
 <div class="card"><small>Khoảng cách</small><b id="ds">-</b></div>
 <div class="card"><small>Chế độ</small><b id="md">-</b></div>
 <div class="card"><small>Rs/R0 · R0</small><b id="rr">-</b></div>
</div>
<button id="park" onclick="act('park')">Bật chế độ đỗ xe</button>
<button id="sgas" class="sec" onclick="sensor('gas',!S.gasOn)">Cảm biến khí</button>
<button id="srad" class="sec" onclick="sensor('radar',!S.radarOn)">Radar</button>
<button onclick="act('silence')">Tắt tiếng còi / Đã kiểm tra xe</button>
<button class="sec" onclick="if(confirm('Chỉ hiệu chuẩn khi ở ngoài trời, không khí sạch. Tiếp tục?'))act('calibrate')">Hiệu chuẩn MQ9</button>
<p id="info" style="color:#667085;font-size:.85em"></p>
</main>
<script>
let S={};
function act(a){fetch('/api/'+a,{method:'POST'}).then(load)}
function sensor(n,on){fetch('/api/sensor?name='+n+'&on='+(on?1:0),{method:'POST'}).then(load)}
function load(){fetch('/api/status').then(r=>r.json()).then(d=>{S=d;
 const b=document.getElementById('banner');
 const txt={NONE:'✅ An toàn',GAS_WARN:'⚠️ Cảnh báo khí độc',PERSON:'🚨 CÓ NGƯỜI BỊ BỎ QUÊN TRÊN XE',GAS_DANGER:'🚨 KHÍ ĐỘC NGUY HIỂM',CRITICAL:'🚨 CÓ NGƯỜI + KHÍ ĐỘC! MỞ CỬA NGAY'};
 b.textContent=d.warmup>0?'⏳ Đang làm nóng cảm biến ('+d.warmup+' s)':txt[d.alarm]+(d.silenced?' (đã tắt tiếng)':'');
 b.className=d.alarm=='NONE'?'ok':(d.alarm=='GAS_WARN'?'warn':'bad');
 co.textContent=d.valid?d.co.toFixed(0):'-';
 fl.textContent=d.valid?Math.max(d.lpg,d.ch4).toFixed(0):'-';
 pr.textContent=d.present?'CÓ':'Không';
 ds.textContent=d.dist>=0?(d.dist/100).toFixed(2)+' m':'-';
 md.textContent=d.parked?(d.grace>0?'Đỗ xe ('+d.grace+' s)':'Đỗ xe'):'Đang lái';
 rr.textContent=d.ratio.toFixed(2)+' · '+d.r0.toFixed(1)+'k';
 park.textContent=d.parked?'Tắt chế độ đỗ xe':'Bật chế độ đỗ xe';
 sgas.textContent=(d.gasOn?'Tắt':'Bật')+' cảm biến khí';
 srad.textContent=(d.radarOn?'Tắt':'Bật')+' radar phát hiện người';
 if(!d.gasOn){co.textContent='TẮT';fl.textContent='TẮT'}
 if(!d.radarOn){pr.textContent='TẮT';ds.textContent='-'}
 info.textContent='Radar UART: '+(d.radarUart?'có dữ liệu':'không có dữ liệu')+' · Điện áp MQ9: '+d.volt.toFixed(2)+' V'+(d.gasFault?' · Cảm biến khí có thể hỏng, kiểm tra dây nối':'')+(d.radarSilent?' · Radar chưa có tín hiệu, kiểm tra dây nối':'')+(d.calibrating?' · Đang hiệu chuẩn':(d.needsCal?' · Cần hiệu chuẩn ở nơi không khí sạch':''));
}).catch(()=>{})}
setInterval(load,1000);load();
</script></body></html>)HTML";

static void handleStatus() {
  const GasReading& g = mq9Get();
  const RadarState& r = radarGet();
  long grace = engineGraceSec(sys, millis());
  char buf[640];
  snprintf(buf, sizeof(buf),
    "{\"alarm\":\"%s\",\"silenced\":%s,\"warmup\":%u,\"valid\":%s,"
    "\"co\":%.1f,\"lpg\":%.1f,\"ch4\":%.1f,\"ratio\":%.3f,\"r0\":%.2f,\"volt\":%.3f,"
    "\"present\":%s,\"dist\":%d,\"radarUart\":%s,\"parked\":%s,\"grace\":%ld,\"gas\":%d,"
    "\"gasOn\":%s,\"radarOn\":%s,\"gasFault\":%s,\"radarSilent\":%s,\"needsCal\":%s,\"calibrating\":%s}",
    alarmName(sys.alarm), isSilenced() ? "true" : "false", (unsigned)mq9WarmupRemainingSec(),
    g.valid ? "true" : "false", g.co, g.lpg, g.ch4, g.ratio, mq9GetR0(), g.voltage,
    r.present ? "true" : "false", r.distanceCm, r.uartAlive ? "true" : "false",
    sys.parked ? "true" : "false", grace, (int)sys.gas,
    sys.gasEnabled ? "true" : "false", sys.radarEnabled ? "true" : "false",
    sys.gasFault ? "true" : "false", sys.radarSilent ? "true" : "false",
    sys.needsCalibration ? "true" : "false", sys.calibrating ? "true" : "false");
  server.send(200, "application/json", buf);
}

void webBegin() {
  WiFi.mode(WIFI_AP);
  WiFi.softAP(WIFI_AP_SSID, WIFI_AP_PASS);
  Serial.printf("[WEB] WiFi: %s / %s  ->  http://%s\n", WIFI_AP_SSID, WIFI_AP_PASS,
                WiFi.softAPIP().toString().c_str());

  server.on("/", HTTP_GET, [] { server.send_P(200, "text/html; charset=utf-8", PAGE); });
  server.on("/api/status", HTTP_GET, handleStatus);
  // ?on=1 / ?on=0 đặt hẳn trạng thái (dùng cho app), không có tham số thì đảo trạng thái
  server.on("/api/park", HTTP_POST, [] {
    actionSetParked(server.hasArg("on") ? server.arg("on") == "1" : !sys.parked);
    server.send(200, "text/plain", "ok");
  });
  // Bật/tắt cảm biến: /api/sensor?name=gas|radar&on=0|1
  server.on("/api/sensor", HTTP_POST, [] {
    String n = server.arg("name");
    if ((n != "gas" && n != "radar") || !server.hasArg("on")) { server.send(400, "text/plain", "bad args"); return; }
    actionSetSensor(n == "gas", server.arg("on") == "1");
    server.send(200, "text/plain", "ok");
  });
  server.on("/api/silence", HTTP_POST, [] {
    actionAcknowledge();
    server.send(200, "text/plain", "ok");
  });
  server.on("/api/calibrate", HTTP_POST, [] {
    bool ok = actionCalibrate();   // ok = đã bắt đầu đo; kết quả xem ở /api/status và tiếng còi
    server.send(ok ? 200 : 409, "text/plain", ok ? "ok" : "fail");
  });
  server.begin();
}

void webLoop() { server.handleClient(); }

#else
void webBegin() {}
void webLoop() {}
#endif
