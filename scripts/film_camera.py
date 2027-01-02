# SPDX-License-Identifier: MIT
"""Records what a UI test plays: film_camera.py <test log> <folder> <word> <simulator, or a recorder of the Mac's screen>

The test prints lines that begin with <word>. "roll <scene>" starts <scene>.mov and "cut <scene>" ends it. What it says in
between, such as where it clicks, goes to <scene>.txt with the time, after the time at which the recording started.
"""
import os
import pathlib
import signal
import subprocess
import sys
import time

PLACES = {"click", "panel"}


def follow(path):
    with open(path) as log:
        while True:
            line = log.readline()
            if line.endswith("\n"):
                yield line
            elif os.getppid() == 1:
                sys.exit("The script that started this camera is gone.")
            else:
                log.seek(log.tell() - len(line))
                time.sleep(0.02)


def roll(source, video, region):
    if region:
        command = [source, region, video]
    else:
        command = ["xcrun", "simctl", "io", source, "recordVideo", "--codec=h264", "--mask=ignored", "--force", video]
    camera = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                              env={**os.environ, "PESTO_RECORD_UNTIL_STOPPED": "1"})
    for said in camera.stdout:
        if "Recording started" in said:
            return camera
    sys.exit(f"The recording of {video} did not start.")


def main(log, folder, word, source):
    camera = notes = None
    corner = (0, 0)
    for line in follow(log):
        failed = line.startswith("Test Case") and " failed (" in line
        words = line.split() if line.startswith(word + ": ") else []
        if camera and (failed or words[2:3] == ["cut"]):
            camera.send_signal(signal.SIGINT)
            camera.wait()
            notes.close()
            camera = None
        elif words[2:3] == ["roll"]:
            scene = pathlib.Path(folder) / words[3]
            notes = open(f"{scene}.txt", "w")
            region = words[4] if len(words) > 4 else None
            corner = [int(n) for n in region.split(",")[:2]] if region else (0, 0)
            camera = roll(source, f"{scene}.mov", region)
            notes.write(f"{time.time():.3f} started\n")
        elif camera and words:
            if words[2] in PLACES and len(words) > 4:
                # The Mac's screen is recorded from under the menu bar, so its places count from there too.
                words[3:5] = [str(int(n) - gone) for n, gone in zip(words[3:5], corner)]
            notes.write(" ".join(words[1:]) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
