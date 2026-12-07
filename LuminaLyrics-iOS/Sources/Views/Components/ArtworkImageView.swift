import SwiftUI

struct ArtworkImageView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackEngine

    let track: Track?
    var size: CGFloat = 52
    var cornerRadius: CGFloat = 10

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.08))

            if let track {
                if track.source == .local,
                   let url = library.resolveURL(relativePath: track.coverRelativePath),
                   let uiImage = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else if track.source == .subsonic,
                          let coverId = track.coverArtId,
                          let artURL = SubsonicService.shared.coverArtURL(coverId: coverId, settings: playback.settings, size: Int(size * 2.5)) {
                    AsyncImage(url: artURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            placeholderIcon
                        }
                    }
                } else if let remote = track.remoteCoverUrl, let artURL = URL(string: remote) {
                    AsyncImage(url: artURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            placeholderIcon
                        }
                    }
                } else {
                    placeholderIcon
                }
            } else {
                placeholderIcon
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }

    private var placeholderIcon: some View {
        Image(systemName: "music.note")
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundColor(.white.opacity(0.45))
    }
}
