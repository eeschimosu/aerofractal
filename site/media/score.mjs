// The demo's soundtrack, synthesised here so there is nothing to license: 8 bars at 128 bpm are exactly 15 seconds.
// Everything wraps around the end, so it loops as cleanly as the picture.
import { writeFileSync } from 'node:fs';

const RATE = 48_000;
const LENGTH = 15 * RATE;
const NOTE = 60 / 128 / 2;
const left = new Float64Array(LENGTH);
const right = new Float64Array(LENGTH);
const wetL = new Float64Array(LENGTH);
const wetR = new Float64Array(LENGTH);
const hz = (midi) => 440 * 2 ** ((midi - 69) / 12);

let seed = 7;
const noise = () => {
  seed = (seed * 16807) % 2147483647;
  return seed / 1073741823.5 - 1;
};

function voice(at, seconds, gain, pan, send, sample) {
  const first = Math.round(at * RATE);
  const count = Math.round(seconds * RATE);
  for (let i = 0; i < count; i += 1) {
    const v = sample(i / RATE, i / count) * gain;
    const n = (first + i) % LENGTH;
    const [l, r] = [v * Math.cos(((pan + 1) * Math.PI) / 4), v * Math.sin(((pan + 1) * Math.PI) / 4)];
    left[n] += l;
    right[n] += r;
    wetL[n] += l * send;
    wetR[n] += r * send;
  }
}

const TAU = Math.PI * 2;
const CHORDS = [
  [38, 57, 61, 64, 66],
  [35, 54, 57, 62, 64],
  [31, 55, 59, 62, 66],
  [33, 52, 59, 62, 64],
];
CHORDS.forEach((chord, bar) => {
  const at = bar * NOTE * 16;
  const length = NOTE * 16 + 0.9;
  const swell = (t) => Math.min(1, t / 0.9) * Math.min(1, (length - t) / 0.9);
  chord.forEach((midi, i) => {
    const f = hz(midi);
    for (const [cents, pan] of [[-5, -0.6], [5, 0.6]]) {
      const g = f * 2 ** (cents / 1200);
      voice(at, length, i ? 0.028 : 0.085, i ? pan : 0, 0.5, (t) => {
        const x = TAU * g * t;
        return swell(t) * (Math.sin(x) + 0.32 * Math.sin(2 * x) + 0.1 * Math.sin(3 * x));
      });
    }
  });
});

// Plucks climb through each chord
const CLIMB = [1, 2, 3, 4, 3, 2, 4, 3, 1, 3, 2, 4, 3, 4, 2, 3];
for (let n = 0; n < 64; n += 1) {
  const f = hz(CHORDS[n >> 4][CLIMB[n % 16]] + (n % 8 === 5 ? 24 : 12));
  voice(n * NOTE, 0.9, n % 4 ? 0.05 : 0.075, n % 2 ? 0.45 : -0.45, 0.7, (t) =>
    Math.min(1, t / 0.004) * Math.exp(-t * 6.5) * Math.sin(TAU * f * t + 1.4 * Math.exp(-t * 16) * Math.sin(TAU * f * 2 * t)));
}

// A soft pulse under the part where windows move
for (let n = 12; n < 56; n += 4) {
  voice(n * NOTE, 0.32, 0.26, 0, 0.05, (t) => Math.min(1, t / 0.003) * Math.exp(-t * 13) * Math.sin(TAU * (47 * t + 2.6 * (1 - Math.exp(-t * 32)))));
}

// Camera moves: band-passed air that rises going in and falls coming out
function air(at, seconds, from, to, gain) {
  let low = 0;
  let band = 0;
  voice(at, seconds, gain, 0, 0.4, (_t, p) => {
    const f = 2 * Math.sin((Math.PI * from * (to / from) ** p) / RATE);
    low += f * band;
    band += f * (noise() - low - 0.55 * band);
    return band * Math.sin(Math.PI * p) ** 2;
  });
}
air(0.3, 2.8, 220, 2600, 0.17);
air(45 * NOTE - 0.08, 0.95, 400, 2400, 0.12);
air(49 * NOTE - 0.08, 0.95, 500, 3000, 0.12);
air(12.5, 2.1, 2400, 200, 0.17);

// A tap for each window that docks
[19, 25, 32, 38, 40].forEach((n, i) => {
  const f = hz([74, 76, 78, 81, 85][i]);
  voice(n * NOTE, 1.1, 0.12, [-0.5, 0.5, -0.5, 0.5, -0.3][i], 0.8, (t) =>
    Math.min(1, t / 0.002) * Math.exp(-t * 7) * (Math.sin(TAU * f * t) + 0.35 * Math.exp(-t * 20) * Math.sin(TAU * f * 2.76 * t)));
});

// Room: ping-pong echo, run twice so the tail of the end is already there at the start
const delay = Math.round(NOTE * 1.5 * RATE);
const echoL = new Float64Array(LENGTH);
const echoR = new Float64Array(LENGTH);
for (let i = 0; i < LENGTH * 2; i += 1) {
  const n = i % LENGTH;
  const back = (n - delay + LENGTH) % LENGTH;
  echoL[n] = wetL[n] * 0.5 + echoR[back] * 0.46;
  echoR[n] = wetR[n] * 0.5 + echoL[back] * 0.46;
}

const wav = Buffer.alloc(44 + LENGTH * 4);
wav.write('RIFF', 0);
wav.writeUInt32LE(36 + LENGTH * 4, 4);
wav.write('WAVEfmt ', 8);
wav.writeUInt32LE(16, 16);
wav.writeUInt16LE(1, 20);
wav.writeUInt16LE(2, 22);
wav.writeUInt32LE(RATE, 24);
wav.writeUInt32LE(RATE * 4, 28);
wav.writeUInt16LE(4, 32);
wav.writeUInt16LE(16, 34);
wav.write('data', 36);
wav.writeUInt32LE(LENGTH * 4, 40);
for (let n = 0; n < LENGTH; n += 1) {
  wav.writeInt16LE(Math.round(Math.tanh(left[n] + echoL[n] * 0.6) * 32000), 44 + n * 4);
  wav.writeInt16LE(Math.round(Math.tanh(right[n] + echoR[n] * 0.6) * 32000), 46 + n * 4);
}
writeFileSync(process.argv[2], wav);
