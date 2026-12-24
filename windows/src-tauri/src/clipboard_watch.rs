//! Decides what to do when an app answers our Ctrl+C after we stopped waiting. Pure module.

/// What is known at one check while watching for a late answer.
#[derive(Debug, Clone, Copy)]
pub struct Observation {
    pub clipboard_changed: bool,
    /// The user pressed a copy key or clicked since we sent Ctrl+C.
    pub user_acted: bool,
    /// The clipboard belongs to the app we sent Ctrl+C to.
    pub owned_by_target: bool,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Verdict {
    KeepWatching,
    /// The late answer to our own Ctrl+C: put the previous clipboard back.
    Restore,
    /// The content may be the user's own copy, or another program's: leave it alone.
    LeaveAlone,
}

pub fn judge(o: Observation) -> Verdict {
    if o.user_acted {
        Verdict::LeaveAlone
    } else if !o.clipboard_changed {
        Verdict::KeepWatching
    } else if o.owned_by_target {
        Verdict::Restore
    } else {
        Verdict::LeaveAlone
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restores_only_the_late_answer_of_the_target_app() {
        let see = |clipboard_changed, user_acted, owned_by_target| {
            judge(Observation {
                clipboard_changed,
                user_acted,
                owned_by_target,
            })
        };
        assert_eq!(see(false, false, false), Verdict::KeepWatching);
        assert_eq!(see(true, false, true), Verdict::Restore);
        // A copy the user made, even in the same app.
        assert_eq!(see(true, true, true), Verdict::LeaveAlone);
        assert_eq!(see(false, true, true), Verdict::LeaveAlone);
        assert_eq!(see(true, false, false), Verdict::LeaveAlone);
    }
}
