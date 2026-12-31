//! Reads a picture of the screen into blocks of text with their place and colours, so each can be
//! covered by its translation. The picture never leaves the computer.

use crate::ocr::order_line;

/// Pixels as Windows gives them: blue, green, red and an unused byte, from the top row down.
#[derive(Clone, Default)]
pub struct Picture {
    pub width: usize,
    pub height: usize,
    pub bgra: Vec<u8>,
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Area {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Area {
    fn right(&self) -> f32 {
        self.x + self.w
    }

    fn bottom(&self) -> f32 {
        self.y + self.h
    }

    fn union(self, other: Area) -> Area {
        let (x, y) = (self.x.min(other.x), self.y.min(other.y));
        Area { x, y, w: self.right().max(other.right()) - x, h: self.bottom().max(other.bottom()) - y }
    }

    /// How much of the smaller one the two share.
    fn overlap(&self, other: &Area) -> f32 {
        let w = self.right().min(other.right()) - self.x.max(other.x);
        let h = self.bottom().min(other.bottom()) - self.y.max(other.y);
        if w <= 0.0 || h <= 0.0 {
            return 0.0;
        }
        w * h / (self.w * self.h).min(other.w * other.h).max(1.0)
    }
}

#[derive(Debug, Clone)]
pub struct Word {
    pub area: Area,
    pub text: String,
}

/// What a recogniser is good at. It turns every other script into a few wrong letters.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Script {
    Latin,
    Arabic,
    Cyrillic,
    Greek,
    Japanese,
    Korean,
    Chinese,
}

impl Script {
    pub fn of_language(tag: &str) -> Script {
        let tag = tag.to_ascii_lowercase();
        match tag.split('-').next().unwrap_or("") {
            "ar" | "fa" | "ur" | "ug" | "ps" => Script::Arabic,
            "ja" => Script::Japanese,
            "ko" => Script::Korean,
            "zh" => Script::Chinese,
            "el" => Script::Greek,
            "ru" | "uk" | "bg" | "be" | "mk" | "kk" => Script::Cyrillic,
            "sr" if !tag.contains("latn") => Script::Cyrillic,
            _ => Script::Latin,
        }
    }

    fn owns(self, c: char) -> bool {
        match self {
            Script::Latin => matches!(c, 'A'..='Z' | 'a'..='z' | '\u{C0}'..='\u{24F}' | '\u{1E00}'..='\u{1EFF}'),
            Script::Arabic => matches!(c, '\u{600}'..='\u{6FF}' | '\u{750}'..='\u{77F}' | '\u{8A0}'..='\u{8FF}' | '\u{FB50}'..='\u{FDFF}' | '\u{FE70}'..='\u{FEFF}'),
            Script::Cyrillic => matches!(c, '\u{400}'..='\u{52F}'),
            Script::Greek => matches!(c, '\u{370}'..='\u{3FF}'),
            Script::Korean => matches!(c, '\u{AC00}'..='\u{D7AF}'),
            Script::Japanese => matches!(c, '\u{3040}'..='\u{30FF}') || is_han(c),
            Script::Chinese => is_han(c),
        }
    }

    /// How sure a line is to be in this script. One East Asian sign stands for about two letters.
    fn score(self, text: &str) -> usize {
        let letters = text.chars().filter(|c| c.is_alphabetic() && self.owns(*c)).count();
        match self {
            Script::Japanese | Script::Korean | Script::Chinese => letters * 2,
            _ => letters,
        }
    }
}

fn is_han(c: char) -> bool {
    matches!(c, '\u{3400}'..='\u{4DBF}' | '\u{4E00}'..='\u{9FFF}')
}

/// Scripts written without spaces between words.
pub fn is_unspaced(c: char) -> bool {
    is_han(c) || matches!(c, '\u{3000}'..='\u{30FF}' | '\u{FF00}'..='\u{FFEF}')
}

pub type Rgb = [u8; 3];

#[derive(Debug, Clone)]
struct Line {
    area: Area,
    text: String,
    words: usize,
    ink: Rgb,
    paper: Rgb,
}

/// One piece of text to translate, in the pixels of the picture.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Block {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    /// Height of one line of the original.
    pub line_height: f32,
    pub lines: usize,
    pub text: String,
    pub ink: Rgb,
    pub paper: Rgb,
}

/// Menus and tables come as one line with wide holes; each part is a text of its own.
fn split_at_holes(mut words: Vec<Word>) -> Vec<Vec<Word>> {
    words.sort_by(|a, b| a.area.x.total_cmp(&b.area.x));
    let height = words.iter().map(|w| w.area.h).fold(0.0, f32::max);
    let mut parts: Vec<Vec<Word>> = Vec::new();
    for word in words {
        match parts.last_mut() {
            Some(part) if part.last().is_some_and(|l| word.area.x - l.area.right() <= height * 1.2) => part.push(word),
            _ => parts.push(vec![word]),
        }
    }
    parts
}

fn area_of(words: &[Word]) -> Area {
    words.iter().skip(1).fold(words[0].area, |all, w| all.union(w.area))
}

/// Each recogniser read the whole picture; every place keeps the reading that fits its script best.
/// Texts that score less than `least` are left out.
fn best_readings(readings: Vec<(Script, Vec<Vec<Word>>)>, least: usize) -> Vec<(Area, String, usize)> {
    let mut all = Vec::new();
    for (script, lines) in readings {
        for words in lines.into_iter().flat_map(split_at_holes) {
            let area = area_of(&words);
            let count = words.len();
            let text = order_line(words.into_iter().map(|w| (w.area.x, w.text)).collect());
            let score = script.score(&text);
            if score >= least {
                // Numbers score nothing anywhere, and the Latin recogniser reads them best.
                all.push((score, (script != Script::Latin) == (score > 0), area, text, count));
            }
        }
    }
    all.sort_by(|a, b| (b.0, b.1).cmp(&(a.0, a.1)));
    let mut kept: Vec<(Area, String, usize)> = Vec::new();
    for (_, _, area, text, count) in all {
        if kept.iter().all(|(other, _, _)| other.overlap(&area) < 0.3) {
            kept.push((area, text, count));
        }
    }
    kept.sort_by(|a, b| a.0.y.total_cmp(&b.0.y).then(a.0.x.total_cmp(&b.0.x)));
    kept
}

fn distance(a: Rgb, b: Rgb) -> f32 {
    let d = |i: usize| f32::from(a[i]) - f32::from(b[i]);
    (d(0) * d(0) + d(1) * d(1) + d(2) * d(2)).sqrt()
}

fn luminance(c: Rgb) -> f32 {
    let part = |v: u8| {
        let v = f32::from(v) / 255.0;
        if v <= 0.03928 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
    };
    0.2126 * part(c[0]) + 0.7152 * part(c[1]) + 0.0722 * part(c[2])
}

fn contrast(a: Rgb, b: Rgb) -> f32 {
    let (a, b) = (luminance(a), luminance(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

fn mean(pixels: impl Iterator<Item = Rgb>) -> Rgb {
    let (mut sum, mut count) = ([0u32; 3], 0u32);
    for p in pixels {
        (0..3).for_each(|i| sum[i] += u32::from(p[i]));
        count += 1;
    }
    sum.map(|v| (v / count.max(1)) as u8)
}

/// The colour of the letters and the one behind them: behind is the most common colour, and the
/// letters are what differs from it the most. Always readable, even over a photo.
fn colours(picture: &Picture, area: Area) -> (Rgb, Rgb) {
    let edge = |v: f32, max: usize| (v.max(0.0) as usize).min(max);
    let (left, right) = (edge(area.x - 2.0, picture.width), edge(area.right() + 2.0, picture.width));
    let (top, bottom) = (edge(area.y - 2.0, picture.height), edge(area.bottom() + 2.0, picture.height));
    let step = (((right - left.min(right)) * (bottom - top.min(bottom)) / 6000) as f32).sqrt().ceil().max(1.0) as usize;
    let mut pixels: Vec<Rgb> = Vec::new();
    for y in (top..bottom).step_by(step) {
        for x in (left..right).step_by(step) {
            let i = (y * picture.width + x) * 4;
            if let Some(p) = picture.bgra.get(i..i + 3) {
                pixels.push([p[2], p[1], p[0]]);
            }
        }
    }
    let bucket = |p: &Rgb| usize::from(p[0] >> 4) << 8 | usize::from(p[1] >> 4) << 4 | usize::from(p[2] >> 4);
    let mut counts = vec![0u32; 4096];
    pixels.iter().for_each(|p| counts[bucket(p)] += 1);
    let common = (0..4096).max_by_key(|i| counts[*i]).unwrap_or(0);
    let paper = mean(pixels.iter().copied().filter(|p| bucket(p) == common));
    let farthest = pixels.iter().map(|p| distance(*p, paper)).fold(0.0, f32::max);
    let ink = mean(pixels.iter().copied().filter(|p| distance(*p, paper) >= farthest * 0.8));
    if contrast(ink, paper) >= 3.0 {
        return (ink, paper);
    }
    let (black, white) = ([17, 17, 17], [255, 255, 255]);
    (if contrast(black, paper) >= contrast(white, paper) { black } else { white }, paper)
}

/// Whether `next` carries on the sentence that ends in `last`, the lowest line of a block as wide as `whole`.
fn continues(whole: &Area, last: &Line, next: &Line) -> bool {
    let (a, b) = (&last.area, &next.area);
    let height = a.h.max(b.h);
    let gap = b.y - a.bottom();
    let near = |x: f32, y: f32| (x - y).abs() <= height;
    let aligned = near(a.x, b.x) || near(a.right(), b.right()) || near(a.x + a.w / 2.0, b.x + b.w / 2.0);
    // Rows of a menu or a list are short; a line that wrapped is long and fills its paragraph.
    let wrapped = (last.words >= 3 && !last.text.chars().any(is_unspaced)) || last.text.chars().filter(|c| is_unspaced(*c)).count() >= 8;
    aligned
        && wrapped
        && a.w >= whole.w * 0.7
        && a.w >= b.w * 0.7
        && height <= a.h.min(b.h) * 1.5
        && gap > -0.4 * height
        && gap < 0.95 * height
        && distance(last.ink, next.ink) < 90.0
        && distance(last.paper, next.paper) < 60.0
}

fn join_lines(text: &mut String, next: &str) {
    let unspaced = text.chars().last().is_some_and(is_unspaced) && next.chars().next().is_some_and(is_unspaced);
    let split_word = text.ends_with('-') && next.chars().next().is_some_and(char::is_lowercase);
    if split_word {
        text.pop();
    } else if !unspaced {
        text.push(' ');
    }
    text.push_str(next);
}

/// A line of the picture as it is written, numbers and signs too, to be selected and copied.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct TextLine {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub text: String,
}

pub fn lines(readings: Vec<(Script, Vec<Vec<Word>>)>) -> Vec<TextLine> {
    best_readings(readings, 0)
        .into_iter()
        .filter(|(_, text, _)| !text.trim().is_empty())
        .map(|(a, text, _)| TextLine { x: a.x, y: a.y, w: a.w, h: a.h, text })
        .collect()
}

/// The texts in the picture, top to bottom, with the lines of a paragraph joined.
pub fn blocks(picture: &Picture, readings: Vec<(Script, Vec<Vec<Word>>)>) -> Vec<Block> {
    let mut open: Vec<(Area, Vec<Line>)> = Vec::new();
    // A lone letter is nearly always an icon, and numbers need no translation.
    for (area, text, words) in best_readings(readings, 2) {
        let (ink, paper) = colours(picture, area);
        let line = Line { area, text, words, ink, paper };
        let home = open
            .iter_mut()
            .filter(|(whole, lines)| lines.last().is_some_and(|last| continues(whole, last, &line)))
            .max_by(|a, b| a.0.bottom().total_cmp(&b.0.bottom()));
        match home {
            Some((whole, lines)) => {
                *whole = whole.union(area);
                lines.push(line);
            }
            None => open.push((area, vec![line])),
        }
    }
    open.into_iter()
        .map(|(area, lines)| {
            let mut text = lines[0].text.clone();
            lines.iter().skip(1).for_each(|l| join_lines(&mut text, &l.text));
            Block {
                x: area.x,
                y: area.y,
                w: area.w,
                h: area.h,
                line_height: lines.iter().map(|l| l.area.h).sum::<f32>() / lines.len() as f32,
                lines: lines.len(),
                text,
                ink: lines[0].ink,
                paper: lines[0].paper,
            }
        })
        .collect()
}

/// The part of the picture inside `x, y, w, h`, cut to its edges. None when nothing is left.
pub fn crop(picture: &Picture, x: i32, y: i32, w: i32, h: i32) -> Option<Picture> {
    let clamp = |v: i32, max: usize| v.clamp(0, max as i32) as usize;
    let (left, right) = (clamp(x, picture.width), clamp(x.saturating_add(w), picture.width));
    let (top, bottom) = (clamp(y, picture.height), clamp(y.saturating_add(h), picture.height));
    if right <= left || bottom <= top || picture.bgra.len() < picture.width * picture.height * 4 {
        return None;
    }
    let mut bgra = Vec::with_capacity((right - left) * (bottom - top) * 4);
    for row in top..bottom {
        let start = (row * picture.width + left) * 4;
        bgra.extend_from_slice(&picture.bgra[start..start + (right - left) * 4]);
    }
    Some(Picture { width: right - left, height: bottom - top, bgra })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A line whose words are 8 pixels a letter, 16 high.
    fn line(x: f32, y: f32, text: &str) -> Vec<Word> {
        let mut at = x;
        text.split(' ')
            .map(|word| {
                let w = word.chars().count() as f32 * 8.0;
                let area = Area { x: at, y, w, h: 16.0 };
                at += w + 6.0;
                Word { area, text: word.into() }
            })
            .collect()
    }

    fn paper(width: usize, height: usize, rgb: Rgb) -> Picture {
        Picture { width, height, bgra: [rgb[2], rgb[1], rgb[0], 0].repeat(width * height) }
    }

    fn texts(lines: Vec<Vec<Word>>) -> Vec<String> {
        blocks(&paper(900, 400, [255; 3]), vec![(Script::Latin, lines)]).into_iter().map(|b| b.text).collect()
    }

    #[test]
    fn wrapped_lines_become_one_paragraph() {
        let read = blocks(
            &paper(900, 400, [255; 3]),
            vec![(Script::Latin, vec![line(10.0, 10.0, "The old king never came"), line(10.0, 34.0, "back from the war")])],
        );
        assert_eq!(read.len(), 1);
        assert_eq!(read[0].text, "The old king never came back from the war");
        assert_eq!((read[0].lines, read[0].line_height, read[0].h), (2, 16.0, 40.0));
    }

    #[test]
    fn rows_of_a_menu_stay_apart() {
        assert_eq!(texts(vec![line(10.0, 10.0, "New game"), line(10.0, 34.0, "Load game"), line(10.0, 58.0, "Quit")]).len(), 3);
        // Far below, or beside: another text.
        assert_eq!(texts(vec![line(10.0, 10.0, "The old king never came"), line(10.0, 90.0, "back from the war")]).len(), 2);
        assert_eq!(texts(vec![line(10.0, 10.0, "The old king never came"), line(500.0, 34.0, "back from the war")]).len(), 2);
    }

    #[test]
    fn a_wide_hole_splits_a_line() {
        let mut bar = line(10.0, 10.0, "File");
        bar.extend(line(70.0, 10.0, "Save as"));
        assert_eq!(texts(vec![bar]), ["File", "Save as"]);
    }

    #[test]
    fn numbers_and_lone_letters_are_left_alone() {
        assert!(texts(vec![line(10.0, 10.0, "12:45"), line(10.0, 60.0, "X"), line(10.0, 110.0, "100 %")]).is_empty());
    }

    #[test]
    fn lines_to_copy_keep_numbers() {
        let read = lines(vec![
            (Script::Arabic, vec![line(10.0, 10.0, "l2:4S"), line(10.0, 60.0, "مرحبا")]),
            (Script::Latin, vec![line(10.0, 10.0, "12:45"), line(10.0, 60.0, "Lo")]),
            (Script::Greek, vec![line(10.0, 110.0, "100 %")]),
        ]);
        assert_eq!(read.iter().map(|l| l.text.as_str()).collect::<Vec<_>>(), ["12:45", "مرحبا", "100 %"]);
    }

    #[test]
    fn each_place_keeps_the_recogniser_of_its_script() {
        let read = blocks(
            &paper(900, 400, [255; 3]),
            vec![
                (Script::Latin, vec![line(10.0, 10.0, "Hello there"), line(10.0, 100.0, "Lo jl")]),
                (Script::Arabic, vec![line(10.0, 10.0, "اه 0"), line(10.0, 100.0, "العالم مرحبا")]),
            ],
        );
        assert_eq!(read.iter().map(|b| b.text.as_str()).collect::<Vec<_>>(), ["Hello there", "مرحبا العالم"]);
        // A tie goes to the other script: Latin letters are what look-alikes turn into.
        let tie = blocks(
            &paper(900, 400, [255; 3]),
            vec![(Script::Latin, vec![line(10.0, 10.0, "nPMBET")]), (Script::Cyrillic, vec![line(10.0, 10.0, "ПРИВЕТ")])],
        );
        assert_eq!(tie[0].text, "ПРИВЕТ");
    }

    #[test]
    fn signs_without_spaces_are_joined_without_spaces() {
        let read = blocks(
            &paper(900, 400, [255; 3]),
            vec![(Script::Japanese, vec![line(10.0, 10.0, "お は よ う ご ざ い ま す"), line(10.0, 34.0, "友 よ")])],
        );
        assert_eq!(read[0].text, "おはようございます友よ");
    }

    #[test]
    fn colours_come_from_the_picture() {
        let mut dark = paper(200, 60, [20, 24, 40]);
        for y in 20..32 {
            for x in (22..120).step_by(4) {
                let i = (y * 200 + x) * 4;
                dark.bgra[i..i + 3].copy_from_slice(&[80, 220, 250]);
            }
        }
        let area = Area { x: 20.0, y: 18.0, w: 102.0, h: 16.0 };
        assert_eq!(colours(&dark, area), ([250, 220, 80], [20, 24, 40]));
        // Nothing to tell apart: still readable.
        let (ink, back) = colours(&paper(200, 60, [200; 3]), area);
        assert!(contrast(ink, back) > 7.0);
        // An area outside the picture must not fail.
        colours(&dark, Area { x: 500.0, y: 500.0, w: 10.0, h: 10.0 });
    }

    #[test]
    fn cropping_stays_inside_the_picture() {
        let mut p = paper(4, 3, [0; 3]);
        p.bgra[(4 + 2) * 4] = 9;
        let cut = crop(&p, 2, 1, 50, 50).unwrap();
        assert_eq!((cut.width, cut.height, cut.bgra[0], cut.bgra.len()), (2, 2, 9, 16));
        assert_eq!(crop(&p, -5, -5, 6, 6).unwrap().width, 1);
        assert!(crop(&p, 9, 0, 5, 5).is_none() && crop(&p, 0, 0, 0, 5).is_none());
    }

    #[test]
    fn recognisers_are_told_apart_by_language() {
        assert_eq!(Script::of_language("ar-SA"), Script::Arabic);
        assert_eq!(Script::of_language("sr-Cyrl-RS"), Script::Cyrillic);
        assert_eq!(Script::of_language("sr-Latn-RS"), Script::Latin);
        assert_eq!(Script::of_language("zh-Hans-CN"), Script::Chinese);
        assert_eq!(Script::of_language("en-US"), Script::Latin);
    }
}
