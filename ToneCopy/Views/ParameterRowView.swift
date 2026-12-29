import SwiftUI

struct ParameterRowView: View {
    let item: ParameterItem

    private var accentColor: Color {
        if item.value == 0 { return AppTheme.textTertiary }
        return item.value > 0 ? AppTheme.positive : AppTheme.negative
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(item.value == 0 ? AppTheme.textTertiary : AppTheme.textSecondary)
                    .frame(width: 20)

                Text(item.title)
                    .font(.system(size: 14, weight: item.value == 0 ? .regular : .medium))
                    .foregroundStyle(item.value == 0 ? AppTheme.textSecondary : AppTheme.textPrimary)

                Spacer()

                Text(item.formattedValue)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(item.value == 0 ? AppTheme.textTertiary : accentColor)
                    .frame(minWidth: 40, alignment: .trailing)
            }

            // Sleek hairline bar matching Apple Photos bipolar / unipolar tracks
            GeometryReader { geo in
                let width = geo.size.width
                let height: CGFloat = 3
                let center = width / 2

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: height)

                    if item.isUnipolar {
                        let fillWidth = max(0, width * CGFloat(item.normalizedValue))
                        Capsule()
                            .fill(accentColor)
                            .frame(width: fillWidth, height: height)
                    } else {
                        // Subtle center tick
                        Rectangle()
                            .fill(Color.white.opacity(0.22))
                            .frame(width: 1, height: 7)
                            .position(x: center, y: height / 2)

                        let magnitude = CGFloat(abs(item.normalizedValue)) * (width / 2)
                        let startX = item.value >= 0 ? center : center - magnitude
                        Capsule()
                            .fill(accentColor)
                            .frame(width: max(0, magnitude), height: height)
                            .offset(x: startX)
                    }
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 8)
    }
}
