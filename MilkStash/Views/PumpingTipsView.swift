// PumpingTipsView.swift
// Curated, gently-worded guidance on increasing pump output and the common
// reasons supply dips. General information with a clear "not medical advice"
// footer — the app encourages, it never diagnoses.

import SwiftUI

struct PumpTip: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let detail: String
}

struct PumpingTipsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var expandedTips: Set<UUID> = []
    @AppStorage("encouragement_tips_intro_dismissed") private var introDismissed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    headerArea

                    if !introDismissed {
                        FFEncouragement(
                            message: "Output isn't a report card. Most dips have an ordinary cause — and most have a fix.",
                            onDismiss: {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    introDismissed = true
                                }
                            }
                        )
                    }

                    tipSection(title: "MAKE MORE MILK", tips: Self.boostTips)
                    tipSection(title: "WHAT CAN CAUSE A DIP", tips: Self.dipCauses)
                    supportSection
                    disclaimer
                }
                .padding(.horizontal, Space.screenPad)
                .padding(.top, 4)
                .padding(.bottom, Space.xl)
            }
            .background(Color.ffBg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .tint(Color.ffTerra)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private var headerArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            FFEyebrow(text: "FOR YOUR PUMPING JOURNEY")
            Text("Pumping tips")
                .font(.ff(size: 32, weight: .regular, design: .serif))
                .foregroundStyle(Color.ffInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    // MARK: - Tip sections

    private func tipSection(title: String, tips: [PumpTip]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FFEyebrow(text: title)
            FFCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(tips.enumerated()), id: \.element.id) { idx, tip in
                        tipRow(tip)
                        if idx < tips.count - 1 {
                            FFDivider().padding(.leading, 60)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func tipRow(_ tip: PumpTip) -> some View {
        let expanded = expandedTips.contains(tip.id)
        return Button {
            Haptics.light()
            withAnimation(.easeInOut(duration: 0.2)) {
                if expanded {
                    expandedTips.remove(tip.id)
                } else {
                    expandedTips.insert(tip.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: Space.m) {
                    ZStack {
                        RoundedRectangle(cornerRadius: IconTile.radius)
                            .fill(Color.ffTerraSoft)
                            .frame(width: IconTile.size, height: IconTile.size)
                        Image(systemName: tip.icon)
                            .font(.ff(size: IconTile.iconPt, weight: .semibold))
                            .foregroundStyle(Color.ffTerra)
                    }

                    Text(tip.title)
                        .font(.ff(size: 15, weight: .semibold))
                        .foregroundStyle(Color.ffInk)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.down")
                        .font(.ff(size: 12, weight: .semibold))
                        .foregroundStyle(Color.ffInk3)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }

                if expanded {
                    Text(tip.detail)
                        .font(.ff(size: 14))
                        .foregroundStyle(Color.ffInk2)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, IconTile.size + Space.m)
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(expanded ? "Collapses this tip" : "Expands this tip")
    }

    // MARK: - Support

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            FFEyebrow(text: "WHEN TO GET SUPPORT")
            FFCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: Space.m) {
                        ZStack {
                            RoundedRectangle(cornerRadius: IconTile.radius)
                                .fill(Color.ffSageSoft)
                                .frame(width: IconTile.size, height: IconTile.size)
                            Image(systemName: "heart.text.square")
                                .font(.ff(size: IconTile.iconPt, weight: .semibold))
                                .foregroundStyle(Color.ffSage)
                        }
                        Text("A lactation consultant changes everything")
                            .font(.ff(size: 15, weight: .semibold))
                            .foregroundStyle(Color.ffInk)
                    }
                    Text("If output stays low after a week or two of changes, an IBCLC (board-certified lactation consultant) can watch a full pump session, check your flange fit, and build a plan for your body — many insurance plans cover visits.")
                        .font(.ff(size: 14))
                        .foregroundStyle(Color.ffInk2)
                    Text("Reach out to your provider promptly for pumping pain that doesn't ease up, cracked or bleeding skin, a hard red painful area, fever or chills, or any concern about your baby's weight gain.")
                        .font(.ff(size: 14))
                        .foregroundStyle(Color.ffInk2)
                }
            }
        }
    }

    private var disclaimer: some View {
        Text("These tips are general information, not medical advice. Every body is different — for guidance that fits you, talk with a lactation consultant or your healthcare provider.")
            .font(.ff(size: 12))
            .foregroundStyle(Color.ffInk3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    // MARK: - Content

    static let boostTips: [PumpTip] = [
        PumpTip(
            icon: "clock",
            title: "Pump more often, not longer",
            detail: "Milk removal is what tells your body to make more — frequency beats marathon sessions. When building supply, many parents aim for 8–10 short sessions across 24 hours. If you can manage one session between 1–5 am, that's when prolactin (the milk-making hormone) runs highest."
        ),
        PumpTip(
            icon: "bolt",
            title: "Try power pumping",
            detail: "Once a day for 3–4 days: pump 20 minutes, rest 10, pump 10, rest 10, pump 10. It mimics a baby's cluster feeding and nudges your body to increase production. Park it during a show you like — the hour goes faster."
        ),
        PumpTip(
            icon: "circle.dashed",
            title: "Check your flange fit",
            detail: "The wrong flange size is one of the most common (and most fixable) output killers. Your nipple should move freely in the tunnel without much of the areola pulled in, and pumping shouldn't hurt. Sizes change over time — what fit at week 2 may not fit at month 4."
        ),
        PumpTip(
            icon: "heart",
            title: "Help your letdown along",
            detail: "Milk flows when you relax. Look at photos or videos of your baby, smell something of theirs, put something warm on your chest for a few minutes first, and massage gently before you start. Stress watching the bottles fill does the opposite — cover them if it helps."
        ),
        PumpTip(
            icon: "hand.raised",
            title: "Use your hands, too",
            detail: "\u{201C}Hands-on pumping\u{201D} — massaging and compressing while you pump, then hand-expressing for a couple of minutes after — can meaningfully increase how much you collect. The pump alone leaves milk behind."
        ),
        PumpTip(
            icon: "arrow.triangle.2.circlepath",
            title: "Refresh your pump parts",
            detail: "Duckbill valves and membranes stretch out and quietly lose suction. With daily pumping, replace them every 4–8 weeks (check your pump brand's guidance). If output dropped and nothing else changed, tired parts are the first suspect."
        ),
        PumpTip(
            icon: "leaf",
            title: "Take care of the machine that makes the milk",
            detail: "Drink to thirst, eat enough, and rest when you genuinely can. No single food magically boosts supply, but running on empty reliably lowers it. Your output reflects the week you've had — not how good a parent you are."
        ),
    ]

    static let dipCauses: [PumpTip] = [
        PumpTip(
            icon: "calendar.badge.minus",
            title: "Longer gaps between sessions",
            detail: "Supply follows demand. Stretched or skipped sessions — a busy week, baby sleeping longer, dropping a pump — tell your body to make less. If output dipped, count your sessions over the last week before changing anything else."
        ),
        PumpTip(
            icon: "wrench.adjustable",
            title: "Worn parts or the wrong flange",
            detail: "A valve past its prime or a flange that's the wrong size can drop output by an ounce or more per session without any change in your actual supply. Cheap to rule out — check these first."
        ),
        PumpTip(
            icon: "moon.zzz",
            title: "Stress and exhaustion",
            detail: "Stress hormones blunt the letdown reflex — it's why many parents pump less at a desk than on a calm weekend morning. It affects what the pump gets out, not necessarily what you make. Anything that lowers the pressure of the session helps."
        ),
        PumpTip(
            icon: "arrow.triangle.swap",
            title: "Hormonal shifts",
            detail: "A dip in the days before and during your period is common and usually temporary. Some hormonal birth control (especially estrogen-containing) can lower supply — worth raising with your provider if the timing lines up. A new pregnancy also changes supply."
        ),
        PumpTip(
            icon: "pills",
            title: "Some everyday medications",
            detail: "Pseudoephedrine (in many decongestants) is known to reduce supply, and some antihistamines may too. Before starting a new medication, a quick check with your pharmacist about lactation effects is worth the minute it takes."
        ),
        PumpTip(
            icon: "chart.line.downtrend.xyaxis",
            title: "Pump output isn't your supply",
            detail: "Babies are far better at getting milk out than any pump. A low-output session — or a low-output day — doesn't by itself mean low supply. Judge trends over a week or two, not single bottles."
        ),
    ]
}

#Preview {
    PumpingTipsView()
}
