//! The system and user prompts of every action, shared so the platforms ask the model the same way.

use serde::{Deserialize, Serialize};

#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
#[derive(Debug, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct PromptRequest {
    /// `fixGrammar`, `rewrite`, `tone`, `smartReply`, `summarize`, `explain`, `expand`, `paraphrase`,
    /// `translate`, `askAI` or `visionSearch`.
    pub action: String,
    pub text: String,
    pub tone: Option<String>,
    /// The language's English name; `None` picks Arabic or English from the text.
    pub target_language: Option<String>,
    /// `ar` or `en`.
    pub ui_language: String,
    pub question: Option<String>,
    pub has_image: bool,
    /// The user's own instruction for this action; replaces the built-in one.
    pub custom: Option<String>,
    /// How the assistant names where it runs, e.g. `Android`. `macOS desktop` also words the
    /// picture prompts for screen captures.
    pub platform: String,
}

#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
#[derive(Debug, PartialEq, Serialize)]
pub struct BuiltPrompt {
    pub system: String,
    pub user: String,
}

fn built(system: impl Into<String>, user: impl Into<String>) -> BuiltPrompt {
    BuiltPrompt {
        system: system.into(),
        user: user.into(),
    }
}

fn contains_mostly_arabic(text: &str) -> bool {
    let arabic = text
        .chars()
        .filter(|c| {
            matches!(c, '\u{0600}'..='\u{06FF}' | '\u{0750}'..='\u{077F}' | '\u{08A0}'..='\u{08FF}'
                | '\u{FB50}'..='\u{FDFF}' | '\u{FE70}'..='\u{FEFF}')
        })
        .count();
    let latin = text.chars().filter(char::is_ascii_alphabetic).count();
    arabic > 0 && arabic >= latin
}

pub fn build_prompt(request: &PromptRequest) -> BuiltPrompt {
    let trimmed = request.text.trim();
    let arabic_ui = request.ui_language != "en";
    let target = || match request.target_language.as_deref() {
        Some(language) => language,
        None if contains_mostly_arabic(trimmed) => "English",
        None => "Arabic",
    };

    if let Some(custom) = request.custom.as_deref().map(str::trim).filter(|c| !c.is_empty()) {
        let system = if request.action != "translate" {
            custom.to_string()
        } else if custom.contains("{language}") {
            custom.replace("{language}", target())
        } else {
            format!("{custom}\nTarget language: {}.", target())
        };
        return built(system, trimmed);
    }

    let response_language = if arabic_ui {
        "Respond in clear, natural Arabic unless the user's question or text clearly asks for another language."
    } else {
        "Respond in clear, natural English unless the user's question or text clearly asks for another language."
    };
    let question = request.question.as_deref().unwrap_or("").trim();

    match request.action.as_str() {
        "fixGrammar" => built(
            "You are an expert editor. Fix all spelling, grammar, punctuation, and typographical errors in the user's text while preserving the exact original language, meaning, and formatting.\nOutput ONLY the corrected text. Do not add quotes, explanations, or preambles.",
            trimmed,
        ),
        "rewrite" => built(
            "You are an expert writer. Rewrite the user's text to improve clarity, flow, and readability while keeping the same language and core meaning.\nOutput ONLY the rewritten text. Do not add quotes, explanations, or preambles.",
            trimmed,
        ),
        "tone" | "toneChange" => built(
            format!(
                "You are an expert copywriter. Rewrite the user's text in a {} tone, keeping the exact same language as the input text and preserving the key message.\nOutput ONLY the rewritten text. Do not add quotes, explanations, or preambles.",
                request.tone.as_deref().unwrap_or("professional")
            ),
            trimmed,
        ),
        "smartReply" => built(
            "You are a helpful communication assistant. Draft a thoughtful, natural, ready-to-send reply to the provided message, matching the language and appropriate formality of the original message.\nOutput ONLY the reply text without commentary.",
            trimmed,
        ),
        "summarize" => built(
            "You are a precise summarizer. Summarize the key points concisely using clean bullet points in the same language as the input text.",
            trimmed,
        ),
        "explain" => built(
            format!("You are a clear, insightful explainer. Explain the user's text simply and concisely in clear points so anyone can immediately understand its meaning and context. {response_language}"),
            trimmed,
        ),
        "expand" => built(
            "You are an articulate writer. Expand and enrich the user's brief text with clear supporting details and smooth transitions, keeping the exact same language as the input.\nOutput ONLY the expanded text. Do not add quotes or meta-commentary.",
            trimmed,
        ),
        "paraphrase" => built(
            "You are a skilled editor. Paraphrase the user's text using fresh wording and sentence structures while keeping the exact same meaning and language.\nOutput ONLY the paraphrased text. Do not add quotes or explanations.",
            trimmed,
        ),
        "translate" => built(
            format!("Translate into {}. Output ONLY the translation.", target()),
            trimmed,
        ),
        "visionSearch" => {
            let mac = request.platform == "macOS desktop";
            let default_question = if mac && arabic_ui {
                "حلّل ما يظهر في هذه اللقطة من الشاشة: اقرأ النص إن وُجد، واشرح المحتوى أو أجب عمّا فيها بوضوح."
            } else if mac {
                "Analyze what is shown in this screen region: extract any key text and clearly explain, identify, or answer what is shown."
            } else if arabic_ui {
                "حلّل ما يظهر في هذه الصورة: اقرأ النص إن وُجد، واشرح المحتوى أو أجب عمّا فيها بوضوح."
            } else {
                "Analyze what is shown in this image: extract any key text and clearly explain, identify, or answer what is shown."
            };
            let user = match (question.is_empty(), trimmed.is_empty()) {
                (false, false) => format!("{question}\n\nAdditional context:\n{trimmed}"),
                (false, true) => question.to_string(),
                (true, false) if !request.has_image => trimmed.to_string(),
                _ => default_question.to_string(),
            };
            built(
                format!("You are RitalAI Visual Assistant{}. You inspect captured screen regions accurately—reading Arabic and English text, identifying UI elements, translating, solving problems, or explaining code/diagrams. {response_language}", if mac { " (Circle to Search on macOS)" } else { "" }),
                user,
            )
        }
        // `askAI`
        _ => {
            let user = match (trimmed.is_empty(), question.is_empty()) {
                (false, false) => format!("Context:\n{trimmed}\n\nRequest:\n{question}"),
                (true, false) => question.to_string(),
                _ => trimmed.to_string(),
            };
            built(
                format!("You are RitalAI, a sharp, helpful {} AI assistant. {response_language}", request.platform),
                user,
            )
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(action: &str, text: &str) -> PromptRequest {
        PromptRequest {
            action: action.into(),
            text: text.into(),
            ui_language: "en".into(),
            platform: "Android".into(),
            ..Default::default()
        }
    }

    #[test]
    fn translation_picks_the_other_language_and_custom_text_names_it() {
        let system = |text| build_prompt(&request("translate", text)).system;
        assert_eq!(system("Hello"), "Translate into Arabic. Output ONLY the translation.");
        assert_eq!(system("مرحباً"), "Translate into English. Output ONLY the translation.");

        let mut custom = request("translate", " Hi ");
        custom.target_language = Some("French".into());
        custom.custom = Some(" Formally into {language}. ".into());
        assert_eq!(build_prompt(&custom), built("Formally into French.", "Hi"));
        custom.custom = Some("Be formal".into());
        assert_eq!(build_prompt(&custom).system, "Be formal\nTarget language: French.");
        custom.action = "rewrite".into();
        assert_eq!(build_prompt(&custom).system, "Be formal");
    }

    #[test]
    fn ask_names_the_platform_and_both_tone_names_work() {
        let mut ask = request("askAI", "text");
        ask.question = Some("why?".into());
        let prompt = build_prompt(&ask);
        assert!(prompt.system.starts_with("You are RitalAI, a sharp, helpful Android AI assistant. Respond in clear, natural English"));
        assert_eq!(prompt.user, "Context:\ntext\n\nRequest:\nwhy?");
        assert!(build_prompt(&request("toneChange", "a")).system.contains("in a professional tone"));
    }

    #[test]
    fn a_picture_alone_gets_the_default_question() {
        let mut vision = request("visionSearch", "");
        vision.has_image = true;
        vision.ui_language = "ar".into();
        let prompt = build_prompt(&vision);
        assert!(prompt.user.starts_with("حلّل"));
        assert!(prompt.system.ends_with("natural Arabic unless the user's question or text clearly asks for another language."));
    }

    #[test]
    fn macos_keeps_its_own_screen_wording() {
        let mut vision = request("visionSearch", "");
        vision.has_image = true;
        vision.platform = "macOS desktop".into();
        let prompt = build_prompt(&vision);
        assert!(prompt.system.starts_with("You are RitalAI Visual Assistant (Circle to Search on macOS). "));
        assert!(prompt.user.contains("screen region"));
    }
}
