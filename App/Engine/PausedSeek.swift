/// Saut exact en pause.
///
/// En pause, libVLC déplace l'horloge sans redessiner l'image. On vise donc un peu avant la cible,
/// puis on avance image par image jusqu'à celle qui la contient. Logique pure, sans VLCKit.
struct PausedSeek {
    enum Action: Equatable { case stepForward, stepBackward, finish }

    /// libVLC présente sa première image jusqu'à environ 240 ms après la position demandée.
    static let lead = 300
    static let maximumSteps = 90

    let target: Int
    let frameDuration: Double
    private(set) var steps = 0
    private var direction = 1

    init(target: Int, frameDuration: Double) {
        self.target = target
        self.frameDuration = frameDuration
    }

    var seekTime: Int { max(0, target - Self.lead) }

    /// Appelé à chaque rappel « image avancée ». `reported` est l'heure lue à ce moment :
    /// elle a une image de retard sur celle qui s'affiche.
    mutating func frameReported(at reported: Int) -> Action {
        defer { steps += 1 }
        if steps == 0 { return .stepForward }
        if steps >= Self.maximumSteps { return .finish }
        // Le premier rappel après un pas donne encore l'heure du saut, pas celle d'une image.
        if steps == 1 { return .stepForward }
        let shown = Double(reported) + frameDuration * Double(direction)
        if direction > 0 {
            if shown > Double(target) + 1 {
                if steps > 2 { return .finish }
                direction = -1
                return .stepBackward
            }
            return shown + frameDuration > Double(target) + 1 ? .finish : .stepForward
        }
        return shown <= Double(target) + 1 || shown <= frameDuration ? .finish : .stepBackward
    }
}
