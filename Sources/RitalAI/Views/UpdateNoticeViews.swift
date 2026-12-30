import RitalAICore
import SwiftUI

/// The small mark in the home header while a newer version is waiting.
struct UpdateHeaderButton: View {
    @ObservedObject var updater: AppUpdaterManager
    let l10n: L10n

    var body: some View {
        if let release = updater.pendingRelease {
            Button(action: updater.showUpdateCard) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(AppColors.link)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColors.elevated))
            }
            .buttonStyle(AuraTileButtonStyle())
            .help(l10n.updateAvailableTitle(release.version))
            .accessibilityLabel(l10n.updateAvailableTitle(release.version))
        }
    }
}

/// A new version, offered on the home page. Never required: "Not now" puts it away for a while.
struct UpdateCard: View {
    @ObservedObject var updater: AppUpdaterManager
    let l10n: L10n

    var body: some View {
        if let release = updater.pendingRelease, updater.showsUpdateCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.updateAvailableTitle(release.version))
                    .font(.system(size: 14, weight: .bold))
                switch updater.status {
                case .downloading:
                    progress(l10n.text("جارٍ التنزيل... سيُعاد تشغيل البرنامج بعده.", "Downloading... The app restarts after it."))
                case .installing:
                    progress(l10n.installingUpdate)
                case .error:
                    // The details are in Settings.
                    Text(l10n.text("تعذّر التحديث. حاول مرة أخرى.", "The update failed. Try again."))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColors.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    buttons(release)
                default:
                    buttons(release)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppColors.link, lineWidth: 1))
        }
    }

    private func progress(_ label: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(label).font(.system(size: 12))
        }
    }

    private func buttons(_ release: GitHubReleaseInfo) -> some View {
        HStack(spacing: 8) {
            Button(l10n.text("حدّث الآن", "Update now")) { updater.downloadAndInstall(release) }
                .buttonStyle(.borderedProminent)
            Button(l10n.text("ليس الآن", "Not now"), action: updater.snooze)
                .buttonStyle(.bordered)
        }
    }
}
