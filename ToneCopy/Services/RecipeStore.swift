import Foundation
import SwiftUI

@MainActor
final class RecipeStore: ObservableObject {
    @Published private(set) var allRecipes: [Recipe] = []
    @Published var selectedCategory: RecipeCategory = .all
    @Published var searchText: String = ""
    @Published private(set) var favoriteIDs: Set<String> = []
    @Published var showFavoritesOnly: Bool = false

    private let favoritesKey = "ToneCopy.FavoriteRecipeIDs"
    private let customRecipesFile = "custom_recipes.json"

    init() {
        loadFavorites()
        loadRecipes()
    }

    var filteredRecipes: [Recipe] {
        var items = allRecipes

        if selectedCategory != .all {
            items = items.filter { $0.category == selectedCategory }
        }

        if showFavoritesOnly {
            items = items.filter { favoriteIDs.contains($0.id) }
        }

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items = items.filter { recipe in
                recipe.name.localizedCaseInsensitiveContains(trimmed) ||
                recipe.subtitle.localizedCaseInsensitiveContains(trimmed) ||
                recipe.category.displayName.localizedCaseInsensitiveContains(trimmed) ||
                (recipe.tag?.localizedCaseInsensitiveContains(trimmed) ?? false)
            }
        }

        return items
    }

    func count(for category: RecipeCategory) -> Int {
        if category == .all { return allRecipes.count }
        return allRecipes.filter { $0.category == category }.count
    }

    func isFavorite(_ recipe: Recipe) -> Bool {
        favoriteIDs.contains(recipe.id)
    }

    func toggleFavorite(_ recipe: Recipe) {
        if favoriteIDs.contains(recipe.id) {
            favoriteIDs.remove(recipe.id)
        } else {
            favoriteIDs.insert(recipe.id)
        }
        UserDefaults.standard.set(Array(favoriteIDs), forKey: favoritesKey)
    }

    func addCustomRecipe(_ recipe: Recipe) {
        var custom = loadCustomRecipes()
        var mutable = recipe
        mutable.isCustom = true
        custom.insert(mutable, at: 0)
        saveCustomRecipes(custom)
        loadRecipes()
    }

    func deleteCustomRecipe(_ recipe: Recipe) {
        var custom = loadCustomRecipes()
        custom.removeAll { $0.id == recipe.id }
        saveCustomRecipes(custom)
        loadRecipes()
    }

    // MARK: - Loading & Persistence

    func loadRecipes() {
        var combined: [Recipe] = loadCustomRecipes()

        if let url = Bundle.main.url(forResource: "Recipes", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let catalog = try? JSONDecoder().decode(RecipeCatalog.self, from: data) {
            combined.append(contentsOf: catalog.recipes)
        }

        self.allRecipes = combined
    }

    private func loadFavorites() {
        let saved = UserDefaults.standard.stringArray(forKey: favoritesKey) ?? []
        self.favoriteIDs = Set(saved)
    }

    private func customRecipesURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent(customRecipesFile)
    }

    private func loadCustomRecipes() -> [Recipe] {
        guard let url = customRecipesURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([Recipe].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveCustomRecipes(_ recipes: [Recipe]) {
        guard let url = customRecipesURL(),
              let data = try? JSONEncoder().encode(recipes) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }
}
