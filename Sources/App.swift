import SwiftUI
import PhotosUI

struct Abo: Identifiable, Codable {
    var id = UUID()
    var nom = ""
    var prix = 0.0
    var cycle = "Mois"
    var debut = Date()
    var photo: Data?

    var parMois: Double {
        if cycle == "An" { return prix / 12 }
        if cycle == "Semaine" { return prix * 52 / 12 }
        return prix
    }

    func tombe(le jour: Date) -> Bool {
        let cal = Calendar.current
        let d = cal.startOfDay(for: debut)
        let j = cal.startOfDay(for: jour)
        if j < d { return false }
        if cycle == "Semaine" {
            let n: Int = cal.dateComponents([.day], from: d, to: j).day ?? 1
            return n % 7 == 0
        }
        if cycle == "An" && cal.component(.month, from: d) != cal.component(.month, from: j) { return false }
        let dernier: Int = cal.range(of: .day, in: .month, for: j)?.count ?? 31
        return cal.component(.day, from: j) == min(cal.component(.day, from: d), dernier)
    }

    var prochain: Date {
        let cal = Calendar.current
        let auj = cal.startOfDay(for: .now)
        var j = max(auj, cal.startOfDay(for: debut))
        for _ in 0..<400 {
            if tombe(le: j) { return j }
            j = cal.date(byAdding: .day, value: 1, to: j) ?? j
        }
        return j
    }
}

@Observable final class Store {
    private let url = URL.documentsDirectory.appending(path: "abos.json")
    var abos: [Abo] = [] {
        didSet { try? JSONEncoder().encode(abos).write(to: url, options: .atomic) }
    }
    init() {
        if let d = try? Data(contentsOf: url), let a = try? JSONDecoder().decode([Abo].self, from: d) { abos = a }
    }
    var mensuel: Double { abos.reduce(0) { $0 + $1.parMois } }
}

func euros(_ v: Double) -> String { v.formatted(.currency(code: "EUR")) }

@main struct AbosApp: App {
    @State private var store = Store()
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Abonnements", systemImage: "creditcard.fill") { ListeView() }
                Tab("Calendrier", systemImage: "calendar") { CalendrierView() }
            }
            .preferredColorScheme(.dark)
            .environment(store)
        }
    }
}

struct Fond: View {
    var body: some View {
        LinearGradient(colors: [.indigo.opacity(0.7), .black, .teal.opacity(0.45)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .background(.black)
            .ignoresSafeArea()
    }
}

struct Logo: View {
    let abo: Abo
    var body: some View {
        Group {
            if let d = abo.photo, let i = UIImage(data: d) {
                Image(uiImage: i).resizable().scaledToFill()
            } else {
                Text(String(abo.nom.prefix(1)).uppercased()).font(.title2.bold())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.indigo.gradient)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(.rect(cornerRadius: 15))
    }
}

struct Ligne: View {
    let abo: Abo
    let detail: String
    var body: some View {
        HStack(spacing: 14) {
            Logo(abo: abo)
            VStack(alignment: .leading) {
                Text(abo.nom).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(euros(abo.prix)).font(.title3.bold())
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
    }
}

struct ListeView: View {
    @Environment(Store.self) private var store
    @State private var edit: Abo?

    private var tries: [Abo] { store.abos.sorted { $0.prochain < $1.prochain } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    total
                    ForEach(tries) { a in
                        Button { edit = a } label: { Ligne(abo: a, detail: detail(a)) }
                            .buttonStyle(.plain)
                            .scrollTransition { c, p in c.scaleEffect(p.isIdentity ? 1.0 : 0.93) }
                    }
                }
                .frame(maxWidth: 700).frame(maxWidth: .infinity).padding()
            }
            .background { Fond() }
            .navigationTitle("Subs")
            .toolbar { Button("Ajouter", systemImage: "plus") { edit = Abo() } }
            .sheet(item: $edit) { AboForm(a: $0) }
        }
    }

    private var total: some View {
        VStack(spacing: 6) {
            Text("Par mois").foregroundStyle(.secondary)
            Text(euros(store.mensuel)).font(.system(size: 52, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text("Soit \(euros(store.mensuel * 12)) par an").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(24)
        .glassEffect(.regular, in: .rect(cornerRadius: 34))
    }

    private func detail(_ a: Abo) -> String {
        let date: String = a.prochain.formatted(.dateTime.day().month(.wide))
        return "Prochain le \(date), par \(a.cycle.lowercased())"
    }
}

struct AboForm: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var a: Abo
    @State private var prix = ""
    @State private var photo: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Logo(abo: a)
                    PhotosPicker("Choisir une photo", selection: $photo, matching: .images)
                }
                TextField("Nom", text: $a.nom)
                TextField("Montant en euros", text: $prix).keyboardType(.decimalPad)
                Picker("Tous les", selection: $a.cycle) {
                    ForEach(["Semaine", "Mois", "An"], id: \.self) { Text($0) }
                }
                DatePicker("Premier prélèvement", selection: $a.debut, displayedComponents: .date)
                Button("Supprimer", role: .destructive) {
                    store.abos.removeAll { $0.id == a.id }
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("OK") { valider() } }
            }
            .onAppear { if a.prix > 0 { prix = String(a.prix) } }
            .task(id: photo) { await charger() }
        }
    }

    private func valider() {
        a.prix = Double(prix.replacingOccurrences(of: ",", with: ".")) ?? 0
        if let i = store.abos.firstIndex(where: { $0.id == a.id }) { store.abos[i] = a }
        else { store.abos.append(a) }
        dismiss()
    }

    private func charger() async {
        guard let d = try? await photo?.loadTransferable(type: Data.self), let i = UIImage(data: d) else { return }
        let taille = CGSize(width: 300, height: 300 * i.size.height / i.size.width)
        a.photo = i.preparingThumbnail(of: taille)?.jpegData(compressionQuality: 0.85)
    }
}

struct CalendrierView: View {
    @Environment(Store.self) private var store
    @State private var mois = Date()
    @State private var choisi = Date()
    private let cal = Calendar.current

    private var cases: [Date?] {
        guard let debut = cal.dateInterval(of: .month, for: mois)?.start else { return [] }
        let nombre: Int = cal.range(of: .day, in: .month, for: mois)?.count ?? 30
        let vides: Int = (cal.component(.weekday, from: debut) + 5) % 7
        var liste: [Date?] = Array(repeating: nil, count: vides)
        for n in 0..<nombre { liste.append(cal.date(byAdding: .day, value: n, to: debut)) }
        return liste
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    grille
                    ForEach(store.abos.filter { $0.tombe(le: choisi) }) { a in
                        Ligne(abo: a, detail: "Prélèvement ce jour")
                    }
                }
                .frame(maxWidth: 700).frame(maxWidth: .infinity).padding()
            }
            .background { Fond() }
            .navigationTitle("Calendrier")
        }
    }

    private var grille: some View {
        VStack(spacing: 14) {
            HStack {
                Button("Avant", systemImage: "chevron.left") { changer(-1) }
                Spacer()
                Text(mois.formatted(.dateTime.month(.wide).year())).font(.title2.bold())
                Spacer()
                Button("Après", systemImage: "chevron.right") { changer(1) }
            }
            .labelStyle(.iconOnly).buttonStyle(.glass)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    Text(["L", "M", "M", "J", "V", "S", "D"][i]).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(cases.enumerated()), id: \.offset) { _, jour in
                    if let jour { jourView(jour) } else { Color.clear.frame(height: 44) }
                }
            }
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    private func jourView(_ jour: Date) -> some View {
        let actif: Bool = cal.isDate(jour, inSameDayAs: choisi)
        let paye: Bool = store.abos.contains { $0.tombe(le: jour) }
        return Button { withAnimation(.bouncy) { choisi = jour } } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: jour))")
                Circle().fill(paye ? Color.teal : Color.clear).frame(width: 7, height: 7)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(actif ? Color.indigo : Color.clear, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func changer(_ n: Int) {
        withAnimation(.smooth) { mois = cal.date(byAdding: .month, value: n, to: mois) ?? mois }
    }
}
