export default async function run(page, ui) {
  // Espera hasta que el canvas de Flutter tenga píxeles no blancos (max 90s).
  await page
    .waitForFunction(
      () => {
        const canvas = document.querySelector("flutter-view canvas, canvas");
        if (!canvas) return false;
        try {
          const gl = canvas.getContext("2d");
          if (!gl) return true; // canvas WebGL: asumimos que ya pintó
          const w = 64,
            h = 64;
          const d = gl.getImageData(0, 0, w, h).data;
          for (let i = 0; i < d.length; i += 4) {
            if (
              d[i + 3] !== 0 &&
              !(d[i] > 250 && d[i + 1] > 250 && d[i + 2] > 250)
            ) {
              return true;
            }
          }
        } catch (_) {
          return true;
        }
        return false;
      },
      { timeout: 90000 },
    )
    .catch(() => "timeout-waiting-pixels");
  await page.waitForTimeout(2500);
  await page.screenshot({ path: "flutter_02.png" });
  return "shot taken";
}
