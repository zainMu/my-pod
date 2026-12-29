"""Three short recordings named like numbered lectures."""
import math, os, struct, subprocess, sys, wave
folder = sys.argv[1]; os.makedirs(folder, exist_ok=True)
for n, name in enumerate(['01 - نظرية التطور _ 1- الطوفان والانتخاب الطبيعي؟', '02 - نظرية التطور _ 2- التطور', '03 - نظرية التطور _ 3- تجربة'], 1):
    with wave.open('/tmp/tone.wav', 'wb') as w:
        w.setparams((1, 2, 22050, 0, 'NONE', ''))
        w.writeframes(b''.join(struct.pack('<h', int(900 * math.sin(i * 0.06))) for i in range(22050 * (2 + n))))
    subprocess.run(['afconvert', '-f', 'm4af', '-d', 'aac', '/tmp/tone.wav', f'{folder}/{name}.m4a'], check=True)
