//! Text recognition with the engine built into Windows. Images never leave the computer.

use crate::screen::{self, is_unspaced};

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
pub fn order_line(mut words: Vec<(f32, String)>) -> String {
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
    let mut line = String::new();
    for word in words {
        // Chinese and Japanese come sign by sign and are written without spaces.
        let unspaced = line.chars().last().is_some_and(is_unspaced) && word.chars().next().is_some_and(is_unspaced);
        if !line.is_empty() && !unspaced {
            line.push(' ');
        }
        line.push_str(&word);
    }
    line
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
pub fn dib_to_bmp(dib: &[u8]) -> Option<Vec<u8>> {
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

/// Width and height of a BMP file.
pub fn bmp_size(bmp: &[u8]) -> Option<(u32, u32)> {
    let side = |i: usize| bmp.get(i..i + 4).map(|b| i32::from_le_bytes([b[0], b[1], b[2], b[3]]).unsigned_abs());
    Some((side(18)?, side(22)?))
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

/// The texts in a part of the screen, with their place and colours. Blocks, like `read_image`.
#[cfg(target_os = "windows")]
pub fn read_screen(picture: screen::Picture) -> Result<Vec<screen::Block>, String> {
    std::thread::spawn(move || {
        let readings = engine::read_all(&picture).map_err(|e| e.to_string())?;
        if readings.is_empty() {
            return Err("No OCR language is installed in Windows".into());
        }
        Ok(screen::blocks(&picture, readings))
    })
    .join()
    .map_err(|_| "Text recognition failed".to_string())?
}

#[cfg(not(target_os = "windows"))]
pub fn read_screen(picture: screen::Picture) -> Result<Vec<screen::Block>, String> {
    let _ = screen::blocks(&picture, Vec::new());
    Err("Text recognition needs Windows".into())
}

/// Everything written in an image file: its lines to copy, and its texts to translate.
#[derive(Debug, Clone, Default, serde::Serialize)]
pub struct ImageReading {
    pub lines: Vec<screen::TextLine>,
    pub blocks: Vec<screen::Block>,
}

/// Blocks, like `read_image`.
#[cfg(target_os = "windows")]
pub fn read_places(bytes: Vec<u8>) -> Result<ImageReading, String> {
    std::thread::spawn(move || {
        let picture = engine::pixels(&bytes).map_err(|e| e.to_string())?;
        let readings = engine::read_all(&picture).map_err(|e| e.to_string())?;
        if readings.is_empty() {
            return Err("No OCR language is installed in Windows".into());
        }
        Ok(ImageReading { lines: screen::lines(readings.clone()), blocks: screen::blocks(&picture, readings) })
    })
    .join()
    .map_err(|_| "Text recognition failed".to_string())?
}

#[cfg(not(target_os = "windows"))]
pub fn read_places(_bytes: Vec<u8>) -> Result<ImageReading, String> {
    let _ = screen::lines(Vec::new());
    Err("Text recognition needs Windows".into())
}

/// `bgra` rows from the top down as a BMP file.
#[cfg(any(target_os = "windows", test))]
fn picture_to_bmp(picture: &screen::Picture) -> Option<Vec<u8>> {
    let mut dib = vec![0u8; 40];
    dib[0..4].copy_from_slice(&40u32.to_le_bytes());
    dib[4..8].copy_from_slice(&i32::try_from(picture.width).ok()?.to_le_bytes());
    dib[8..12].copy_from_slice(&i32::try_from(picture.height).ok()?.to_le_bytes());
    dib[12..14].copy_from_slice(&1u16.to_le_bytes());
    dib[14..16].copy_from_slice(&32u16.to_le_bytes());
    // BMP rows go from the bottom up.
    picture.bgra.chunks_exact(picture.width.max(1) * 4).rev().for_each(|row| dib.extend_from_slice(row));
    dib_to_bmp(&dib)
}

#[cfg(target_os = "windows")]
mod engine {
    use super::{better, order_line, picture_to_bmp, Reading};
    use crate::screen::{Area, Picture, Script, Word};
    use windows::core::{Error, Result};
    use windows::Win32::Foundation::E_INVALIDARG;
    use windows::Graphics::Imaging::{
        BitmapAlphaMode, BitmapDecoder, BitmapInterpolationMode, BitmapPixelFormat, BitmapTransform, ColorManagementMode, ExifOrientationMode,
        SoftwareBitmap,
    };
    use windows::Media::Ocr::OcrEngine;
    use windows::Storage::Streams::{DataWriter, InMemoryRandomAccessStream};

    fn open(bytes: &[u8]) -> Result<BitmapDecoder> {
        let writer = DataWriter::new()?;
        writer.WriteBytes(bytes)?;
        let stream = InMemoryRandomAccessStream::new()?;
        stream.WriteAsync(&writer.DetachBuffer()?)?.get()?;
        stream.Seek(0)?;
        BitmapDecoder::CreateAsync(&stream)?.get()
    }

    pub fn pixels(bytes: &[u8]) -> Result<Picture> {
        let decoder = open(bytes)?;
        let data = decoder
            .GetPixelDataTransformedAsync(
                BitmapPixelFormat::Bgra8,
                BitmapAlphaMode::Ignore,
                &BitmapTransform::new()?,
                ExifOrientationMode::IgnoreExifOrientation,
                ColorManagementMode::DoNotColorManage,
            )?
            .get()?
            .DetachPixelData()?;
        Ok(Picture { width: decoder.PixelWidth()? as usize, height: decoder.PixelHeight()? as usize, bgra: data.to_vec() })
    }

    /// The bitmap to read and how much larger than the picture it is; `grow` is the size wanted.
    fn decode(bytes: &[u8], grow: f64) -> Result<(SoftwareBitmap, f64)> {
        let decoder = open(bytes)?;
        let transform = BitmapTransform::new()?;
        let (w, h) = (decoder.PixelWidth()?, decoder.PixelHeight()?);
        let limit = OcrEngine::MaxImageDimension()?;
        let scale = grow.min(f64::from(limit) / f64::from(w.max(h).max(1)));
        if scale != 1.0 {
            let fit = |side: u32| ((f64::from(side) * scale) as u32).max(1);
            transform.SetScaledWidth(fit(w))?;
            transform.SetScaledHeight(fit(h))?;
            transform.SetInterpolationMode(BitmapInterpolationMode::Fant)?;
        }
        let bitmap = decoder
            .GetSoftwareBitmapTransformedAsync(
                BitmapPixelFormat::Bgra8,
                BitmapAlphaMode::Premultiplied,
                &transform,
                ExifOrientationMode::RespectExifOrientation,
                ColorManagementMode::DoNotColorManage,
            )?
            .get()?;
        Ok((bitmap, scale))
    }

    /// Screens show small text, which is read far better enlarged; a large picture has large text.
    const ENLARGE_UP_TO_PIXELS: usize = 2_400_000;

    /// The lines each installed recogniser finds, one recogniser for every script.
    pub fn read_all(picture: &Picture) -> Result<Vec<(Script, Vec<Vec<Word>>)>> {
        let bmp = picture_to_bmp(picture).ok_or_else(|| Error::from(E_INVALIDARG))?;
        let grow = if picture.width * picture.height <= ENLARGE_UP_TO_PIXELS { 2.0 } else { 1.0 };
        let (bitmap, scale) = decode(&bmp, grow)?;
        let mut languages = Vec::new();
        for language in OcrEngine::AvailableRecognizerLanguages()? {
            let tag = language.LanguageTag()?.to_string();
            let script = Script::of_language(&tag);
            match languages.iter_mut().find(|(known, _)| *known == script) {
                Some(slot) if tag.to_ascii_lowercase().starts_with("en") => slot.1 = language,
                Some(_) => {}
                None => languages.push((script, language)),
            }
        }
        let shrink = |v: f32| (f64::from(v) / scale) as f32;
        let mut readings = Vec::new();
        for (script, language) in languages {
            let engine = OcrEngine::TryCreateFromLanguage(&language)?;
            let mut lines = Vec::new();
            for line in engine.RecognizeAsync(&bitmap)?.get()?.Lines()? {
                let mut words = Vec::new();
                for word in line.Words()? {
                    let r = word.BoundingRect()?;
                    let area = Area { x: shrink(r.X), y: shrink(r.Y), w: shrink(r.Width), h: shrink(r.Height) };
                    words.push(Word { area, text: word.Text()?.to_string() });
                }
                lines.push(words);
            }
            readings.push((script, lines));
        }
        Ok(readings)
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
        let (bitmap, _) = decode(bytes, 1.0)?;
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

    #[test]
    fn a_screen_picture_becomes_a_bmp_from_the_bottom_up() {
        let bgra = [[1u8, 0, 0, 0], [2, 0, 0, 0]].concat();
        let bmp = picture_to_bmp(&screen::Picture { width: 1, height: 2, bgra }).unwrap();
        assert_eq!((bmp.len(), bmp[54], bmp[58]), (62, 2, 1));
    }

    #[test]
    fn chinese_and_japanese_signs_are_not_spaced() {
        assert_eq!(line(&[(0.0, "友"), (10.0, "よ"), (30.0, "RPG"), (60.0, "だ")]), "友よ RPG だ");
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
