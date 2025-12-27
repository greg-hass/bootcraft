import SwiftUI

/// Sheet view displaying boot configuration verification results
struct VerificationResultView: View {
    let result: BootVerificationResult
    let onDismiss: () -> Void
    var onForceEject: (() -> Void)? = nil

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Overall status header
                    HStack {
                        Image(systemName: result.overallStatus ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(result.overallStatus ? .green : .orange)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.overallStatus ? "Boot Configuration OK" : "Issues Found")
                                .font(.title2)
                                .fontWeight(.bold)

                            Text(result.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(result.overallStatus ? Color.green.opacity(0.1) : Color.orange.opacity(0.1))
                    )

                    Divider()

                    // Individual checks
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Verification Details")
                            .font(.headline)
                            .padding(.horizontal)

                        ForEach(result.checks) { check in
                            VerificationCheckRow(check: check)
                        }
                    }

                    if !result.overallStatus {
                        Divider()

                        // Recommendations
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Recommended Actions")
                                .font(.headline)
                                .padding(.horizontal)

                            VStack(alignment: .leading, spacing: 8) {
                                if result.checks.contains(where: { !$0.passed && $0.name.contains("sync") }) {
                                    RecommendationRow(
                                        icon: "arrow.clockwise",
                                        text: "Click 'Refresh Boot Menu' to synchronize"
                                    )
                                }

                                if result.checks.contains(where: { !$0.passed && ($0.name.contains("bootloader") || $0.name.contains("grub.cfg")) }) {
                                    RecommendationRow(
                                        icon: "arrow.triangle.2.circlepath",
                                        text: "Reformat the drive to reinstall the bootloader"
                                    )
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Boot Verification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let forceEject = onForceEject, !result.overallStatus {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Eject Anyway") {
                            forceEject()
                        }
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDismiss()
                    }
                }
            }
        }
        .frame(minWidth: 600, minHeight: 500)
    }
}

/// Row displaying a single verification check
struct VerificationCheckRow: View {
    let check: BootVerificationCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: check.statusIcon)
                    .font(.title3)
                    .foregroundStyle(check.passed ? .green : .red)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(check.name)
                        .font(.subheadline)
                        .fontWeight(.medium)

                    Text(check.message)
                        .font(.caption)
                        .foregroundStyle(check.passed ? .secondary : .red)
                }

                Spacer()
            }

            if let details = check.details {
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 36)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .padding(.horizontal)
    }
}

/// Row showing a recommendation
struct RecommendationRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.blue)
                .frame(width: 24)

            Text(text)
                .font(.subheadline)

            Spacer()
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.blue.opacity(0.1))
        )
    }
}
