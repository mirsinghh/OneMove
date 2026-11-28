// Lets a real phone (caregiver) reach OneMove running on the emulator (patient).
//
// The emulator sits behind the PC's private network: its address (10.0.2.15) only exists inside
// the PC, so phones on the Wi-Fi cannot connect to it. This script:
//   1. forwards PC 127.0.0.1:<hostPort> -> emulator :47800 (hdc fport), and
//   2. listens on every PC network address on :47800 and relays to that forward.
// The phone then connects to <PC Wi-Fi address>:47800 with the pairing code shown on the emulator.
//
//   node emulator_bridge.js [device=127.0.0.1:5555]
//
// Windows Firewall must allow this node.exe to receive connections. If the phone cannot connect, check for a
// "Node.js JavaScript Runtime" Block rule (wf.msc): the Node bundled with DevEco Studio often has one,
// while a normal Node.js install (C:\Program Files\nodejs\node.exe) is usually allowed.
'use strict';
const net = require('net');
const os = require('os');
const { execFileSync } = require('child_process');

const DEVICE = process.argv[2] || '127.0.0.1:5555';
const PUBLIC_PORT = 47800;
const HOST_PORT = 47810; // PC-local end of the hdc forward
const HDC = process.env.HDC ||
  'C:\\Program Files\\Huawei\\DevEco Studio\\sdk\\default\\openharmony\\toolchains\\hdc.exe';

function hdc(args) {
  try {
    return execFileSync(HDC, ['-t', DEVICE].concat(args), { encoding: 'utf8' }).trim();
  } catch (e) {
    return String(e.message);
  }
}

console.log('hdc fport:', hdc(['fport', `tcp:${HOST_PORT}`, 'tcp:47800']));

const server = net.createServer((phone) => {
  const emu = net.connect(HOST_PORT, '127.0.0.1');
  const who = `${phone.remoteAddress}:${phone.remotePort}`;
  console.log(`${new Date().toLocaleTimeString()} caregiver connected from ${who}`);
  phone.pipe(emu);
  emu.pipe(phone);
  const close = () => {
    phone.destroy();
    emu.destroy();
  };
  phone.on('error', close);
  emu.on('error', close);
  phone.on('close', () => {
    console.log(`${new Date().toLocaleTimeString()} caregiver ${who} disconnected`);
    close();
  });
  emu.on('close', close);
});

server.on('error', (e) => {
  console.error(`Cannot listen on port ${PUBLIC_PORT}: ${e.message}`);
  console.error('Another forward may be using it (hdc fport ls / hdc fport rm tcp:47800 tcp:47800).');
  process.exit(1);
});

server.listen(PUBLIC_PORT, '0.0.0.0', () => {
  const ips = [];
  Object.values(os.networkInterfaces()).forEach((list) => (list || []).forEach((a) => {
    if (a.family === 'IPv4' && !a.internal) {
      ips.push(a.address);
    }
  }));
  console.log(`Bridge ready. On the caregiver phone use one of: ${ips.map((ip) => `${ip}:${PUBLIC_PORT}`).join('  ')}`);
  console.log('(the one on the same Wi-Fi as the phone, usually 192.168.x.x). Ctrl+C to stop.');
});

process.on('SIGINT', () => {
  console.log('\nRemoving hdc forward:', hdc(['fport', 'rm', `tcp:${HOST_PORT}`, 'tcp:47800']));
  process.exit(0);
});
