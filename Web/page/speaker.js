// Plays the samples the page sends, in order; silence if it runs out.
class Speaker extends AudioWorkletProcessor {
  constructor() {
    super();
    this.queue = [];
    this.at = 0;
    this.missed = 0;
    this.port.onmessage = e => this.queue.push(e.data);
  }
  process(_, [[left, right]]) {
    let i = 0;
    while (i < left.length && this.queue.length) {
      const both = this.queue[0], half = both.length / 2;
      const n = Math.min(left.length - i, half - this.at);
      left.set(both.subarray(this.at, this.at + n), i);
      right.set(both.subarray(half + this.at, half + this.at + n), i);
      i += n;
      this.at += n;
      if (this.at === half) { this.queue.shift(); this.at = 0; }
    }
    if (i < left.length) { this.missed += left.length - i; this.port.postMessage(this.missed); }
    return true;
  }
}
registerProcessor('speaker', Speaker);
