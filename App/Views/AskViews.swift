import SwiftUI

/// „Wer ist deine Mama?“ Die Antwort wird dauerhaft gemerkt.
struct SlotQuestion: View {
    let slot: Slot
    let answered: () -> Void
    @Environment(AppModel.self) private var model
    @State private var chosen: Set<String> = []

    private var persons: [Person] {
        let all = model.people.visiblePersons
        // Wer schon eine andere Rolle hat oder du selbst bist, steht hinten.
        func isTaken(_ p: Person) -> Bool { model.people.me == p.id || model.people.role(of: p.id) != nil }
        return slot.among.isEmpty ? all.filter { !isTaken($0) } + all.filter(isTaken) : all.filter { slot.among.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle(slot.question, slot.isGroup ? "Tippe alle an, die dazugehören. Ich merke es mir." : "Tippe auf das Gesicht. Ich merke es mir für immer.")
            if persons.isEmpty {
                Label(model.index.isWorking ? "Die Gesichter in deinen Bildern werden noch entdeckt. Bis dahin suche ich ohne diese Angabe." : "Ich habe noch keine Gesichter gefunden, die infrage kommen.", systemImage: "person.crop.circle.badge.questionmark")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 18) {
                    ForEach(persons.prefix(60)) { p in
                        Button {
                            if slot.isGroup { withAnimation(.bouncy) { if chosen.contains(p.id) { chosen.remove(p.id) } else { chosen.insert(p.id) } } } else { model.people.relate(slot.key, to: [p.id]); answered() }
                        } label: { PersonBadge(person: p, isOn: chosen.contains(p.id), size: 78) }
                            .buttonStyle(PressStyle()).task { await model.people.loadPortrait(p) }
                    }
                }
                .padding(.horizontal, 20).sensoryFeedback(.selection, trigger: chosen)
            }
            HStack(spacing: 12) {
                if slot.isGroup {
                    Button { model.people.relate(slot.key, to: chosen.sorted()); answered() } label: { Text("Das sind alle").font(.headline).foregroundStyle(.black).frame(height: 32).padding(.horizontal, 8) }.glassButton(prominent: true).disabled(chosen.isEmpty)
                }
                Button { model.search.skipped.insert(slot.key); answered() } label: { Text(slot.key.hasPrefix("name:") && slot.among.isEmpty ? "Das ist kein Mensch" : "Ohne diese Angabe suchen").font(.subheadline.weight(.medium)).frame(height: 32).padding(.horizontal, 6) }.glassButton()
            }
            .padding(.horizontal, 20)
        }
    }
}

/// Der Satz mit seinen Lücken: Was fehlt, steht als gestrichelter Platzhalter da.
struct SlotSentence: View {
    let filter: SearchFilter
    var body: some View {
        Flow(spacing: 8) {
            ForEach(filter.terms, id: \.self) { t in Label(t.title, systemImage: t.symbol).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 7).background(Theme.gold, in: .capsule) }
            ForEach(filter.slots) { s in
                Label(s.title, systemImage: "questionmark.circle").foregroundStyle(Theme.gold).padding(.horizontal, 12).padding(.vertical, 7).overlay { Capsule().strokeBorder(Theme.gold, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
            }
            if let p = filter.program { Label(p.title, systemImage: p.symbol).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(LinearGradient(colors: p.colors, startPoint: .leading, endPoint: .trailing), in: .capsule) }
            if let m = filter.minutes { Label("\(m) Minuten", systemImage: "timer").foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(.white.opacity(0.16), in: .capsule) }
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 20)
    }
}

/// Rückfragen zu einer ungenauen Beschreibung. Ein Tipp ergänzt den Satz.
struct FollowUps: View {
    let questions: [FollowUp]
    let pick: (FollowUp.Answer) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(questions) { q in
                VStack(alignment: .leading, spacing: 10) {
                    Label(q.question, systemImage: q.symbol).font(.system(.headline, design: .serif)).padding(.horizontal, 20)
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(q.answers, id: \.self) { a in
                                Button { pick(a) } label: { Text(a.title).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10) }.buttonStyle(PressStyle()).pane(touch: true)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }
}
