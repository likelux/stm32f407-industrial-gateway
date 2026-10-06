// 用 Node.js 内置 https 下载文件（绕过 Windows schannel）
// 用法: node node-download.js <url> <输出路径> [--head] [--timeout=秒] [--no-resume]
//
// 特性：
//   - 断点续传：若目标文件已存在且服务器支持 Range，从断点继续
//   - 可配置停滞超时：默认 600 秒无数据才判超时（慢链路友好）
//   - 自动跟随重定向
//
// 背景：本机 curl/PowerShell 走 schannel 时拿不到 TLS 凭据
//       （SEC_E_NO_CREDENTIALS 0x8009030e），Node 自带 TLS 栈可绕过。

const https = require('https');
const http = require('http');
const fs = require('fs');
const { URL } = require('url');

const rawArgs = process.argv.slice(2);
const headOnly = rawArgs.includes('--head');
const noResume = rawArgs.includes('--no-resume');

let stallTimeoutMs = 600000; // 默认 10 分钟无数据判超时
const toArg = rawArgs.find(a => a.startsWith('--timeout='));
if (toArg) {
  const sec = parseInt(toArg.split('=')[1], 10);
  if (!isNaN(sec) && sec > 0) stallTimeoutMs = sec * 1000;
}

const positional = rawArgs.filter(a => !a.startsWith('--'));
const [urlStr, outPath] = positional;

if (!urlStr || (!headOnly && !outPath)) {
  console.error('用法: node node-download.js <url> <输出路径> [--head] [--timeout=秒] [--no-resume]');
  process.exit(2);
}

const MAX_REDIRECTS = 10;

function fmt(bytes) {
  if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + ' MB';
  if (bytes >= 1024) return (bytes / 1024).toFixed(1) + ' KB';
  return bytes + ' B';
}

function fetch(urlStr, depth = 0, resumeFrom = 0) {
  if (depth > MAX_REDIRECTS) {
    console.error('错误: 重定向次数过多');
    process.exit(5);
  }

  const u = new URL(urlStr);
  const mod = u.protocol === 'https:' ? https : http;

  // 必须带 User-Agent：部分镜像（如清华 TUNA）会拒绝无 UA 的请求并返回 403。
  // 2026-09-14 实测：同一 URL 用 curl 可下（206），用无 UA 的 Node 请求被拒（403）。
  const headers = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36',
    'Accept': '*/*',
    'Accept-Encoding': 'identity',
  };
  if (resumeFrom > 0 && !headOnly) {
    headers['Range'] = `bytes=${resumeFrom}-`;
  }

  console.log(`  [${depth}] ${u.protocol}//${u.host}${u.pathname}`);
  if (resumeFrom > 0) console.log(`       断点续传，从 ${fmt(resumeFrom)} 开始`);

  const req = mod.request(u, { method: headOnly ? 'HEAD' : 'GET', headers }, (res) => {
    const code = res.statusCode;

    if (code >= 300 && code < 400 && res.headers.location) {
      res.resume();
      const next = new URL(res.headers.location, u).toString();
      return fetch(next, depth + 1, resumeFrom);
    }

    if (headOnly) {
      console.log(`  HTTP ${code}`);
      console.log(`  Content-Length: ${res.headers['content-length'] || '未知'}`);
      console.log(`  支持断点续传: ${res.headers['accept-ranges'] === 'bytes' ? '是' : '否/未知'}`);
      res.resume();
      return;
    }

    // 206 = 续传成功；200 = 服务器忽略 Range，需从头写
    let append = false;
    if (code === 206) {
      append = true;
    } else if (code === 200) {
      if (resumeFrom > 0) console.log('       服务器不支持续传，从头下载');
      append = false;
    } else {
      console.error(`错误: HTTP ${code}`);
      res.resume();
      process.exit(3);
    }

    const lenHeader = parseInt(res.headers['content-length'] || '0', 10);
    const total = append ? resumeFrom + lenHeader : lenHeader;
    let received = append ? resumeFrom : 0;
    let lastPct = -1;

    const out = fs.createWriteStream(outPath, { flags: append ? 'a' : 'w' });

    res.on('data', (chunk) => {
      received += chunk.length;
      if (total > 0) {
        const pct = Math.floor((received / total) * 100);
        if (pct >= lastPct + 5) {
          lastPct = pct;
          process.stdout.write(`\r  下载中 ${pct}%  (${fmt(received)} / ${fmt(total)})          `);
        }
      }
    });

    res.pipe(out);
    out.on('finish', () => {
      if (total > 0) process.stdout.write('\r');
      console.log(`  完成: ${outPath}`);
      console.log(`  大小: ${fmt(received)}`);
      if (total > 0 && received < total) {
        console.error(`  [警告] 未下完（期望 ${fmt(total)}，实得 ${fmt(received)}）`);
        console.error(`  重跑同一命令可断点续传。`);
        process.exit(4);
      }
    });
    out.on('error', (e) => {
      console.error('写入失败: ' + e.message);
      process.exit(6);
    });
  });

  // 停滞超时（每次收到数据都会重置计时）
  const timer = () => {
    req.setTimeout(stallTimeoutMs, () => {
      console.error(`\n超时：${stallTimeoutMs / 1000} 秒内无数据。`);
      console.error('已下载的部分会保留，重跑同一命令可断点续传。');
      req.destroy();
      process.exit(8);
    });
  };
  timer();

  req.on('error', (e) => {
    console.error(`请求失败: ${e.code || ''} ${e.message}`);
    console.error('已下载的部分会保留，重跑同一命令可断点续传。');
    process.exit(7);
  });

  req.end();
}

// 计算断点
let resumeFrom = 0;
if (!headOnly && !noResume && outPath && fs.existsSync(outPath)) {
  resumeFrom = fs.statSync(outPath).size;
}

console.log('开始:');
fetch(urlStr, 0, resumeFrom);
