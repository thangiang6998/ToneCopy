import Foundation

enum RecipeCategory: String, CaseIterable, Codable, Identifiable {
    case all
    case warmFilm
    case cleanWhite
    case stageFix
    case korean
    case street
    case blackWhite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all:
            return "Tất cả"
        case .warmFilm:
            return "Warm Film"
        case .cleanWhite:
            return "Clean White"
        case .stageFix:
            return "Sửa ám đèn sân khấu"
        case .korean:
            return "Hàn Quốc"
        case .street:
            return "Đường phố"
        case .blackWhite:
            return "Đen trắng"
        }
    }

    var shortChipName: String {
        switch self {
        case .all:
            return "Tất cả"
        case .warmFilm:
            return "Warm Film"
        case .cleanWhite:
            return "Clean White"
        case .stageFix:
            return "Đèn sân khấu"
        case .korean:
            return "Hàn Quốc"
        case .street:
            return "Đường phố"
        case .blackWhite:
            return "Đen trắng"
        }
    }

    var symbolName: String {
        switch self {
        case .all:
            return "sparkles"
        case .warmFilm:
            return "film.stack"
        case .cleanWhite:
            return "sun.max"
        case .stageFix:
            return "light.beacon.max"
        case .korean:
            return "heart"
        case .street:
            return "building.2"
        case .blackWhite:
            return "circle.lefthalf.filled"
        }
    }
}
