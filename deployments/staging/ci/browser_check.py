"""Open the staging web app in headless Chrome and fail on CSP violations or
console errors, and if Flutter never mounts. Used by the CI "Staging config"
job: python3 browser_check.py http://localhost:8088/"""
import os
import sys
import time

from selenium import webdriver
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By

url = sys.argv[1]
opts = webdriver.ChromeOptions()
for a in ("--headless=new", "--no-sandbox", "--disable-dev-shm-usage", "--window-size=1280,900"):
    opts.add_argument(a)
opts.set_capability("goog:loggingPrefs", {"browser": "ALL"})
driver_dir = os.environ.get("CHROMEWEBDRIVER", "")
service = Service(os.path.join(driver_dir, "chromedriver")) if driver_dir else Service()
d = webdriver.Chrome(service=service, options=opts)
try:
    d.get(url)
    mounted = False
    for _ in range(60):
        if d.find_elements(By.CSS_SELECTOR, "flutter-view, flt-glass-pane"):
            mounted = True
            break
        time.sleep(1)
    time.sleep(5)  # let the first frame, fonts and API calls happen
    d.save_screenshot("staging-home.png")
    logs = d.get_log("browser")
    for e in logs:
        print(f"[{e['level']}] {e['message']}")
    bad = [e for e in logs if "Content Security Policy" in e["message"] or e["level"] == "SEVERE"]
    if not mounted:
        sys.exit("Flutter app did not mount")
    if bad:
        sys.exit(f"{len(bad)} console error(s) / CSP violation(s)")
    print("Browser check passed: app mounted, no CSP violations or console errors.")
finally:
    d.quit()
