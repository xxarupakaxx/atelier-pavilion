// Ultra-lightweight procedural Web Audio API soundscape & feedback (strictly OFF by default).
// AudioContext initializes only after explicit user toggle via SOUND [M].

export class PavilionAudio {
  private ctx: AudioContext | null = null;
  private enabled = false;

  get isEnabled(): boolean {
    return this.enabled;
  }

  toggle(): boolean {
    this.enabled = !this.enabled;
    if (this.enabled) {
      if (!this.ctx) {
        const AudioCtor =
          window.AudioContext ||
          (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
        if (AudioCtor) {
          this.ctx = new AudioCtor();
        }
      }
      if (this.ctx && this.ctx.state === "suspended") {
        void this.ctx.resume();
      }
      this.playTone(523.25, 0.1, "sine", 0.05);
    }
    return this.enabled;
  }

  playPrismAlign(): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    const chord = [523.25, 659.25, 783.99, 1046.5, 1174.66];
    chord.forEach((f, i) => {
      this.playToneAt(f, now + i * 0.032, 0.55, "sine", 0.034);
    });
  }

  playPortalEnter(index: number): void {
    if (!this.enabled || !this.ctx) return;
    const notes = [349.23, 392.0, 440.0, 523.25, 587.33, 659.25];
    const f = notes[index % notes.length];
    const now = this.ctx.currentTime;
    this.playToneAt(f, now, 0.24, "sine", 0.055);
    this.playToneAt(f * 1.5, now + 0.05, 0.28, "triangle", 0.03);
  }

  playChronicleSwitch(mode: number): void {
    if (!this.enabled || !this.ctx) return;
    const notes = [440.0, 554.37, 659.25];
    const f = notes[mode % notes.length];
    const now = this.ctx.currentTime;
    this.playToneAt(f, now, 0.16, "sine", 0.042);
    this.playToneAt(f * 1.25, now + 0.04, 0.18, "triangle", 0.025);
  }

  playMonitorFocus(focused: boolean): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playSweep(focused ? 420 : 660, focused ? 740 : 380, now, 0.16, 0.038);
  }

  playArchWhoosh(): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playSweep(520, 140, now, 0.22, 0.045);
    this.playToneAt(880, now, 0.12, "sine", 0.025);
  }

  playReturnHall(): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playToneAt(587.33, now, 0.16, "sine", 0.045);
    this.playToneAt(440.0, now + 0.06, 0.22, "sine", 0.04);
  }

  playOceanRipple(): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playSweep(320, 680, now, 0.22, 0.05);
    this.playToneAt(880, now + 0.07, 0.34, "sine", 0.032);
  }

  playShatter(): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playToneAt(1318.5, now, 0.34, "triangle", 0.065);
    this.playToneAt(1760.0, now + 0.04, 0.30, "sine", 0.05);
    this.playSweep(180, 48, now, 0.62, 0.10);
  }

  playPulse(overdrive: boolean): void {
    if (!this.enabled || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.playSweep(overdrive ? 440 : 280, 64, now, 0.24, 0.085);
    if (overdrive) {
      this.playToneAt(880, now, 0.16, "triangle", 0.04);
    }
  }

  playCoreBreak(combo: number): void {
    if (!this.enabled || !this.ctx) return;
    const base = 440 * Math.pow(1.06, Math.min(combo, 12));
    this.playTone(base, 0.18, "triangle", 0.06);
    this.playTone(base * 1.25, 0.24, "sine", 0.045);
  }

  dispose(): void {
    if (this.ctx) {
      void this.ctx.close();
      this.ctx = null;
    }
  }

  private playTone(freq: number, duration: number, type: OscillatorType, gainAmt: number): void {
    if (!this.ctx) return;
    this.playToneAt(freq, this.ctx.currentTime, duration, type, gainAmt);
  }

  private playToneAt(
    freq: number,
    startTime: number,
    duration: number,
    type: OscillatorType,
    gainAmt: number
  ): void {
    if (!this.ctx) return;
    const osc = this.ctx.createOscillator();
    const gain = this.ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, startTime);
    gain.gain.setValueAtTime(0.0001, startTime);
    gain.gain.exponentialRampToValueAtTime(gainAmt, startTime + 0.015);
    gain.gain.exponentialRampToValueAtTime(0.0001, startTime + duration);
    osc.connect(gain);
    gain.connect(this.ctx.destination);
    osc.start(startTime);
    osc.stop(startTime + duration + 0.02);
  }

  private playSweep(
    fromFreq: number,
    toFreq: number,
    startTime: number,
    duration: number,
    gainAmt: number
  ): void {
    if (!this.ctx) return;
    const osc = this.ctx.createOscillator();
    const gain = this.ctx.createGain();
    osc.type = "sine";
    osc.frequency.setValueAtTime(fromFreq, startTime);
    osc.frequency.exponentialRampToValueAtTime(toFreq, startTime + duration);
    gain.gain.setValueAtTime(gainAmt, startTime);
    gain.gain.exponentialRampToValueAtTime(0.0001, startTime + duration);
    osc.connect(gain);
    gain.connect(this.ctx.destination);
    osc.start(startTime);
    osc.stop(startTime + duration + 0.02);
  }
}
