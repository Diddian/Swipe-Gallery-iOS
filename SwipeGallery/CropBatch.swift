struct CropBatch {
    private let ids: [String]
    private var next = 0

    init(ids: [String]) {
        self.ids = ids
    }

    var currentID: String? { next < ids.count ? ids[next] : nil }
    var count: Int { ids.count }
    var position: Int { min(next + 1, count) }

    mutating func advance() {
        if next < ids.count { next += 1 }
    }
}
