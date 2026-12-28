import SwiftUI

/// Borderless sliding-capsule multi-option selector matching native desktop settings ergonomics.
struct CapsuleSegmentedPicker<Selection: Hashable>: View {
    let options: [Selection]
    @Binding var selection: Selection
    var horizontalPadding: CGFloat = 9
    var height: CGFloat = 24
    var expandsToFill: Bool = false
    let title: (Selection) -> String

    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let isSelected = option == selection
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selection = option
                    }
                } label: {
                    let label = title(option)
                    ZStack {
                        // Reserve constant medium-weight width so switching selection never shifts segment widths.
                        Text(label)
                            .font(.system(size: 11.5, weight: .medium))
                            .hidden()
                        Text(label)
                            .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, horizontalPadding)
                    .frame(maxWidth: expandsToFill ? .infinity : nil)
                    .frame(minWidth: expandsToFill ? nil : 36, minHeight: height)
                    .contentShape(Capsule())
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.18))
                                .matchedGeometryEffect(id: "capsuleKnob", in: pillNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.06))
        )
        .fixedSize(horizontal: !expandsToFill, vertical: true)
    }
}

/// Labeled settings row with left title and right-aligned sliding capsule selector.
struct CapsulePickerRow<Selection: Hashable>: View {
    let title: LocalizedStringKey
    let options: [Selection]
    @Binding var selection: Selection
    var info: LocalizedStringKey? = nil
    let optionTitle: (Selection) -> String

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let info {
                    ParameterInfoBadge(text: info)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CapsuleSegmentedPicker(
                options: options,
                selection: $selection,
                title: optionTitle
            )
        }
        .frame(minHeight: 28)
    }
}
