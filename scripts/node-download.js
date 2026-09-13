// 用 Node.js 内置 https（OpenSSL 栈，不走 Windows schannel）下载文件
// 用法: node node-download.js <url> <输出路径> [--head]
//
// 背景：本机沙箱内 curl/PowerShell 走 schannel 时无法获取 TLS 凭据
//       （SEC_E_NO_CREDENTIALS 0x8009030e），但 Node 自带 TLS 栈可绕过。

const https = require('https');
const http = require('http');
const fs = require('fs');
const { URL } = require('url');

const args = process.argv.slice(2);
const headOnly = args.includes('--head');
const [urlStr, outPath] = args.filter(a => a !== '--head');

if (!urlStr) {
  console.error('用法: node node-download.js <url> <输出路径> [--head]');
  process.exit(2);
}

const MAX_REDIRECTS = 8;

function fetch(urlStr, depth = 0) {
  if (depth > MAX_REDIRECTS) {
    console.error('错误: 重定向次数过多');
    process.exit(5);
  }

  const u = new URL(urlStr);
  const mod = u.protocol === 'https:' ? https : http;

  console.log(`  [${depth}] ${u.protocol}//${u.host}${u.pathname}`);

  const req = mod.request(u, { method: headOnly ? 'HEAD' : 'GET' }, (res) => {
    const code = res.statusCode;

    if (code >= 300 && code < 400 && res.headers.location) {
      res.resume();
      const next = new URL(res.headers.location, u).toString();
      return fetch(next, depth + 1);
    }

    if (code !== 200) {
      console.error(`错误: HTTP ${code}`);
      res.resume();
      process.exit(3);
    }

    if (headOnly) {
      console.log(`  HTTP ${code}  Content-Length: ${res.headers['content-length'] || '未知'}`);
      console.log(`  Content-Type: ${res.headers['content-type'] || '未知'}`);
      res.resume();
      return;
    }

    const total = parseInt(res.headers['content-length'] || '0', 10);
    let received = 0;
    let lastPct = -1;

    const out = fs.createWriteStream(outPath);
    res.on('data', (chunk) => {
      received += chunk.length;
      if (total > 0) {
        const pct = Math.floor((received / total) * 100);
        if (pct >= lastPct + 10) {
          lastPct = pct;
          process.stdout.write(`\r  下载中 ${pct}%  (${(received / 1048576).toFixed(1)} / ${(total / 1048576).toFixed(1)} MB)`);
        }
      }
    });

    res.pipe(out);
    out.on('finish', () => {
      if (total > 0) process.stdout.write('\r');
      console.log(`  完成: ${outPath}`);
      console.log(`  大小: ${(received / 1048576).toFixed(1)} MB`);
      if (total > 0 && received !== total) {
        console.error(`  警告: 大小不符（期望 ${total} 字节，实得 ${received} 字节）`);
        process.exit(4);
      }
    });
    out.on('error', (e) => {
      console.error('写入失败: ' + e.message);
      process.exit(6);
    });
  });

  req.on('error', (e) => {
    console.error(`请求失败: ${e.code || ''} ${e.message}`);
    process.exit(7);
  });

  req.setTimeout(120000, () => {
    console.error('超时');
    req.destroy();
    process.exit(8);
  });

  req.end();
}

console.log('开始:');
fetch(urlStr);
