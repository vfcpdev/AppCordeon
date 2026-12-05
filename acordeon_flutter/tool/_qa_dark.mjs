export default async function run(page, ui) {
  // Esperar al primer frame
  await page.waitForFunction(() => !!document.querySelector("canvas"), {
    timeout: 60000,
  });
  await page.waitForTimeout(3000);
  // Localizar el botón de alternar tema (luna/sol) — el tooltip lo anuncia
  const snap = await ui.snapshot();
  const toggle = snap.match(
    /@(e\d+) (?:button|link)[^\n]*(?:Cambiar|tema|luna|moon|sun)/i,
  )?.[1];
  if (!toggle) return { error: "toggle not found", snap: snap.slice(0, 800) };
  await ui.click(toggle);
  await page.waitForTimeout(2500);
  await page.screenshot({ path: "flutter_dark.png" });
  return "dark shot taken";
}
