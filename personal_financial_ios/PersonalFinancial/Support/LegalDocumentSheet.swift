import SwiftUI

struct LegalDocumentSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let kind: LegalDocumentKind

    private var doc: LegalDocumentContent { kind.document }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Effective \(doc.effectiveDate)", systemImage: kind.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.brand.opacity(0.12), in: Capsule())

                        Text(doc.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("SUMMARY")
                            .font(.caption2.weight(.semibold))
                            .tracking(0.4)
                            .foregroundStyle(Color.brand)
                        Text(doc.summary)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.brand.opacity(0.22), lineWidth: 1)
                    }

                    ForEach(doc.sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(section.heading)
                                .font(.headline)

                            ForEach(section.paragraphs, id: \.self) { paragraph in
                                Text(paragraph)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if !section.bullets.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(section.bullets, id: \.self) { bullet in
                                        HStack(alignment: .top, spacing: 8) {
                                            Circle()
                                                .fill(Color.brand)
                                                .frame(width: 6, height: 6)
                                                .padding(.top, 6)
                                                .accessibilityHidden(true)
                                            Text(bullet)
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if let mailURL = URL(string: "mailto:\(LegalDocuments.supportEmail)") {
                        Link(destination: mailURL) {
                            Label("Contact \(LegalDocuments.supportEmail)", systemImage: "envelope")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.brand)
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(doc.title)
            .inlineNavigationTitle()
            .toolbar {
                if let webURL = session.legalPageURL(path: kind.webPath) {
                    ToolbarItem(placement: .cancellationAction) {
                        Link(destination: webURL) {
                            Label("Web version", systemImage: "safari")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 520, idealHeight: 640)
        #endif
    }
}
