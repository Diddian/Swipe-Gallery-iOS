// Shared still and video crop mode labels and cycle.
enum CropFrameMode: CaseIterable, Equatable {
    case locked, freeform, original

    var label: String {
        switch self {
        case .locked: "Lock ratio"
        case .freeform: "Freeform"
        case .original: "Original"
        }
    }

    var next: Self {
        switch self {
        case .locked: .freeform
        case .freeform: .original
        case .original: .locked
        }
    }
}

