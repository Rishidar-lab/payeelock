#!/usr/bin/env python3
"""PayeeLock — web/render_check.py — Render the web app with headless Firefox and
capture screenshots + key text (UX review, §8). LOCAL render only (not Aevum Testnet)."""
import time
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:4199/"
OUT = __import__("os").path.join(__import__("os").path.dirname(__import__("os").path.abspath(__file__)), "..", "evidence")
SCREENS = {
    "screen1_payee_registration": "1. Payee Registration",
    "screen2_invoice_builder": "2. Invoice Builder",
    "screen3_payment_console": "3. Payment Console",
    "screen4_payment_receipt": "4. Payment Receipt",
}

with sync_playwright() as p:
    browser = p.firefox.launch()
    page = browser.new_page(viewport={"width": 1440, "height": 1000})
    page.goto(BASE, wait_until="networkidle")
    page.wait_for_timeout(1000)
    print("TITLE:", page.title())
    banner = page.locator("[data-testid='network-banner']")
    print("NETWORK_BANNER:", banner.inner_text() if banner.count() else "NOT FOUND")
    page.screenshot(path=f"{OUT}/WEB_APP_HOME.png")

    tabs = page.locator("nav.tabs .tab")
    print("TAB_COUNT:", tabs.count())
    for i in range(tabs.count()):
        name = SCREENS.get(f"screen{i+1}_payee_registration", f"tab{i+1}")
        tabs.nth(i).click()
        page.wait_for_timeout(500)
        page.screenshot(path=f"{OUT}/{name}.png")
        # collect key text of the screen
        text = page.locator("main.main").inner_text()
        print(f"--- {name} ---")
        print("\n".join(line for line in text.splitlines() if line.strip())[:600])
    # Mobile viewport
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(BASE, wait_until="networkidle")
    page.wait_for_timeout(500)
    page.screenshot(path=f"{OUT}/WEB_APP_HOME_MOBILE.png")
    print("MOBILE screenshot saved.")
    browser.close()
print("RENDER_CHECK_DONE")
