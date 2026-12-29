import type { AppLanguage } from "../types/rital";

/** The same wording as on Android and macOS. */
export function visionPrompt(lang: AppLanguage): { system: string; user: string } {
  const ar = lang === "ar";
  return {
    system:
      "You are RitalAI Visual Assistant. You inspect captured screen regions accurately—reading Arabic and English text, identifying UI elements, translating, solving problems, or explaining code/diagrams. " +
      `Respond in clear, natural ${ar ? "Arabic" : "English"} unless the user's question or text clearly asks for another language.`,
    user: ar
      ? "حلّل ما يظهر في هذه الصورة: اقرأ النص إن وُجد، واشرح المحتوى أو أجب عمّا فيها بوضوح."
      : "Analyze what is shown in this image: extract any key text and clearly explain, identify, or answer what is shown.",
  };
}

/** Shrinks an image to what AI providers need: a JPEG with the longest side at most 1024, as base64. */
export async function toJpegBase64(image: Blob): Promise<string> {
  const bitmap = await createImageBitmap(image);
  const scale = Math.min(1, 1024 / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(bitmap.width * scale));
  canvas.height = Math.max(1, Math.round(bitmap.height * scale));
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("No canvas");
  // JPEG has no transparency; without this it turns black.
  ctx.fillStyle = "#fff";
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  const url = canvas.toDataURL("image/jpeg", 0.82);
  return url.slice(url.indexOf(",") + 1);
}
