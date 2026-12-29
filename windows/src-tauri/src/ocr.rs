//! Text recognition with the engine built into Windows. Images never leave the computer.

/// What was read, and whether Windows has no Arabic recogniser installed.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Reading {
    pub text: String,
    pub arabic_missing: bool,
}

fn is_arabic(c: char) -> bool {
    matches!(c, '\u{0600}'..='\u{06FF}' | '\u{0750}'..='\u{077F}' | '\u{08A0}'..='\u{08FF}' | '\u{FB50}'..='\u{FDFF}' | '\u{FE70}'..='\u{FEFF}')
}

fn arabic_letters(text: &str) -> usize {
    text.chars().filter(|c| c.is_alphabetic() && is_arabic(*c)).count()
}

fn other_letters(text: &str) -> usize {
    text.chars().filter(|c| c.is_alphabetic() && !is_arabic(*c)).count()
}

/// Words of one line, given with their left edge, in reading order. An Arabic line reads from the
/// right, but the foreign words inside it keep their own order.
fn order_line(mut words: Vec<(f32, String)>) -> String {
    words.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut words: Vec<String> = words.into_iter().map(|(_, w)| w).collect();
    let all = words.concat();
    if arabic_letters(&all) > other_letters(&all) {
        words.reverse();
        let mut i = 0;
        while i < words.len() {
            let run = words[i..].iter().take_while(|w| other_letters(w) > 0 && arabic_letters(w) == 0).count();
            words[i..i + run].reverse();
            i += run.max(1);
        }
    }
    words.join(" ")
}

/// Each engine only reads its own script and turns the other one into a few wrong letters.
fn better(arabic: String, other: String) -> String {
    if arabic_letters(&arabic) > other_letters(&other) {
        arabic
    } else if other.trim().is_empty() {
        arabic
    } else {
        other
    }
}

/// A clipboard bitmap (`CF_DIB`) is a BMP file without its 14 byte file header.
fn dib_to_bmp(dib: &[u8]) -> Option<Vec<u8>> {
    let u32_at = |i: usize| dib.get(i..i + 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]));
    let header = u32_at(0)? as usize;
    if header < 40 || dib.len() <= header {
        return None;
    }
    let bits = u16::from_le_bytes([dib[14], dib[15]]);
    let compression = u32_at(16)?;
    let used = u32_at(32)? as usize;
    let masks = match (header, compression) {
        (40, 3) => 12,
        (40, 6) => 16,
        _ => 0,
    };
    let colours = if used > 0 {
        used
    } else if bits <= 8 {
        1usize << bits
    } else {
        0
    };
    let offset = 14 + header + masks + colours.checked_mul(4)?;
    let size = 14 + dib.len();
    if offset >= size {
        return None;
    }
    let mut bmp = Vec::with_capacity(size);
    bmp.extend_from_slice(b"BM");
    bmp.extend_from_slice(&u32::try_from(size).ok()?.to_le_bytes());
    bmp.extend_from_slice(&[0; 4]);
    bmp.extend_from_slice(&u32::try_from(offset).ok()?.to_le_bytes());
    bmp.extend_from_slice(dib);
    Some(bmp)
}

/// Reads a clipboard bitmap.
pub fn read_dib(dib: &[u8]) -> Result<Reading, String> {
    read_image(&dib_to_bmp(dib).ok_or("Unsupported clipboard image")?)
}

/// Reads an image file (PNG, JPEG, BMP, ...). Blocks, so call it away from the main thread.
#[cfg(target_os = "windows")]
pub fn read_image(bytes: &[u8]) -> Result<Reading, String> {
    let bytes = bytes.to_vec();
    // A thread of its own: a pooled one may have been left in a COM mode that cannot wait.
    std::thread::spawn(move || engine::read(&bytes).map_err(|e| e.to_string()))
        .join()
        .map_err(|_| "Text recognition failed".to_string())?
}

#[cfg(not(target_os = "windows"))]
pub fn read_image(_bytes: &[u8]) -> Result<Reading, String> {
    Err("Text recognition needs Windows".into())
}

#[cfg(target_os = "windows")]
mod engine {
    use super::{better, order_line, Reading};
    use windows::core::Result;
    use windows::Graphics::Imaging::{
        BitmapAlphaMode, BitmapDecoder, BitmapPixelFormat, BitmapTransform, ColorManagementMode, ExifOrientationMode,
        SoftwareBitmap,
    };
    use windows::Media::Ocr::OcrEngine;
    use windows::Storage::Streams::{DataWriter, InMemoryRandomAccessStream};

    fn decode(bytes: &[u8]) -> Result<SoftwareBitmap> {
        let writer = DataWriter::new()?;
        writer.WriteBytes(bytes)?;
        let stream = InMemoryRandomAccessStream::new()?;
        stream.WriteAsync(&writer.DetachBuffer()?)?.get()?;
        stream.Seek(0)?;
        let decoder = BitmapDecoder::CreateAsync(&stream)?.get()?;
        let transform = BitmapTransform::new()?;
        let (w, h) = (decoder.PixelWidth()?, decoder.PixelHeight()?);
        let limit = OcrEngine::MaxImageDimension()?;
        let longest = w.max(h);
        if longest > limit {
            let fit = |side: u32| ((u64::from(side) * u64::from(limit) / u64::from(longest)) as u32).max(1);
            transform.SetScaledWidth(fit(w))?;
            transform.SetScaledHeight(fit(h))?;
        }
        decoder
            .GetSoftwareBitmapTransformedAsync(
                BitmapPixelFormat::Bgra8,
                BitmapAlphaMode::Premultiplied,
                &transform,
                ExifOrientationMode::RespectExifOrientation,
                ColorManagementMode::DoNotColorManage,
            )?
            .get()
    }

    fn recognise(engine: &OcrEngine, bitmap: &SoftwareBitmap) -> Result<String> {
        let mut lines = Vec::new();
        for line in engine.RecognizeAsync(bitmap)?.get()?.Lines()? {
            let mut words = Vec::new();
            for word in line.Words()? {
                words.push((word.BoundingRect()?.X, word.Text()?.to_string()));
            }
            lines.push(order_line(words));
        }
        Ok(lines.join("\n").trim().to_string())
    }

    pub fn read(bytes: &[u8]) -> Result<Reading> {
        let bitmap = decode(bytes)?;
        let (mut arabic, mut english, mut any) = (None, None, None);
        for language in OcrEngine::AvailableRecognizerLanguages()? {
            let tag = language.LanguageTag()?.to_string().to_ascii_lowercase();
            let slot = if tag.starts_with("ar") {
                &mut arabic
            } else if tag.starts_with("en") {
                &mut english
            } else {
                &mut any
            };
            slot.get_or_insert(language);
        }
        let run = |language: &Option<windows::Globalization::Language>| -> Result<String> {
            match language {
                Some(l) => recognise(&OcrEngine::TryCreateFromLanguage(l)?, &bitmap),
                None => Ok(String::new()),
            }
        };
        Ok(Reading {
            text: better(run(&arabic)?, run(if english.is_some() { &english } else { &any })?),
            arabic_missing: arabic.is_none(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(words: &[(f32, &str)]) -> String {
        order_line(words.iter().map(|(x, w)| (*x, w.to_string())).collect())
    }

    #[test]
    fn an_arabic_line_reads_from_the_right() {
        assert_eq!(line(&[(0.0, "العالم"), (90.0, "يا"), (140.0, "مرحبا")]), "مرحبا يا العالم");
        assert_eq!(line(&[(140.0, "مرحبا"), (90.0, "يا"), (0.0, "العالم")]), "مرحبا يا العالم");
    }

    #[test]
    fn foreign_words_inside_arabic_keep_their_order() {
        assert_eq!(
            line(&[(0.0, "الجديد"), (60.0, "Visual"), (120.0, "Studio"), (190.0, "برنامج"), (260.0, "استخدم")]),
            "استخدم برنامج Visual Studio الجديد"
        );
    }

    #[test]
    fn an_english_line_reads_from_the_left() {
        assert_eq!(line(&[(50.0, "world"), (0.0, "Hello"), (90.0, "42")]), "Hello world 42");
        assert_eq!(line(&[]), "");
    }

    #[test]
    fn the_engine_of_the_right_script_wins() {
        let (ar, en) = ("مرحبا يا عالم".to_string(), "Lo jl".to_string());
        assert_eq!(better(ar.clone(), en), ar);
        assert_eq!(better("اه".into(), "Hello world".into()), "Hello world");
        assert_eq!(better(String::new(), "Hello".into()), "Hello");
        assert_eq!(better("١٢٣".into(), String::new()), "١٢٣");
    }

    fn dib(bits: u16, compression: u32, extra: usize) -> Vec<u8> {
        let mut d = vec![0u8; 40 + extra + 16];
        d[0..4].copy_from_slice(&40u32.to_le_bytes());
        d[14..16].copy_from_slice(&bits.to_le_bytes());
        d[16..20].copy_from_slice(&compression.to_le_bytes());
        d
    }

    #[test]
    fn a_clipboard_bitmap_becomes_a_bmp_file() {
        let offset = |b: &[u8]| u32::from_le_bytes([b[10], b[11], b[12], b[13]]);
        let plain = dib_to_bmp(&dib(32, 0, 0)).unwrap();
        assert_eq!((&plain[..2], offset(&plain), plain.len()), (&b"BM"[..], 54, 70));
        assert_eq!(offset(&dib_to_bmp(&dib(32, 3, 12)).unwrap()), 66);
        assert_eq!(offset(&dib_to_bmp(&dib(8, 0, 1024)).unwrap()), 54 + 1024);
        assert_eq!(dib_to_bmp(&[1, 2, 3]), None);
        assert_eq!(dib_to_bmp(&dib(8, 0, 0)), None);
    }
}
