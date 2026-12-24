//
//  GroceryEmoji.swift
//  GrocerySync
//

import Foundation

/// Picks a sticker for an item from its name.
nonisolated enum GroceryEmoji {
    static let fallback = "🛍️"

    /// The longest matching entry wins, so "peanut butter" isn't shown as butter.
    static func emoji(for name: String) -> String {
        let text = normalized(name)
        return entries.first { text.contains($0.key) }?.emoji ?? fallback
    }

    /// Lowercase singular words with a space on both sides, so only whole words match.
    private static func normalized(_ text: String) -> String {
        let words = text.lowercased().split { !$0.isLetter }.map { singular(String($0)) }
        return " " + words.joined(separator: " ") + " "
    }

    private static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        if word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if ["oes", "ches", "shes", "xes", "sses"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
        return String(word.dropLast())
    }

    private static let entries: [(key: String, emoji: String)] = catalog
        .flatMap { emoji, names in
            names.split(separator: ",").map { (key: normalized(String($0)), emoji: emoji) }
        }
        .sorted { ($0.key.count, $0.key) > ($1.key.count, $1.key) }

    private static let catalog: [String: String] = [
        // Fruit
        "🍎": "apple, applesauce", "🍐": "pear", "🍊": "orange, clementine, mandarin, tangerine, grapefruit",
        "🍋": "lemon", "🍋‍🟩": "lime", "🍌": "banana, plantain", "🍉": "watermelon", "🍇": "grape",
        "🍓": "strawberry, jam, jelly", "🫐": "blueberry, blackberry, raspberry, berry", "🍈": "melon, cantaloupe, honeydew",
        "🍒": "cherry, cranberry", "🍑": "peach, nectarine, apricot, plum", "🥭": "mango, papaya", "🍍": "pineapple",
        "🥥": "coconut, coconut milk", "🥝": "kiwi",
        // Vegetables
        "🍅": "tomato, tomato sauce, marinara, salsa, ketchup", "🍆": "eggplant", "🥑": "avocado, guacamole",
        "🫛": "pea, snap pea, edamame", "🥦": "broccoli, cauliflower",
        "🥬": "lettuce, spinach, kale, cabbage, bok choy, chard, arugula, celery, romaine",
        "🥒": "cucumber, zucchini, pickle", "🌶️": "chili, jalapeno, jalapeño, hot sauce, sriracha", "🫑": "bell pepper, pepper",
        "🌽": "corn", "🥕": "carrot", "🧄": "garlic", "🧅": "onion, shallot, scallion, leek", "🥔": "potato",
        "🍠": "sweet potato, yam", "🫚": "ginger", "🍄": "mushroom", "🎃": "pumpkin, squash",
        "🌿": "herb, basil, cilantro, parsley, mint, rosemary, thyme, dill, spice, cinnamon, oregano",
        // Bakery and pantry
        "🍞": "bread, toast, loaf", "🥖": "baguette", "🥐": "croissant", "🥯": "bagel, cream cheese", "🫓": "tortilla, pita, naan, wrap",
        "🥨": "pretzel", "🥞": "pancake, pancake mix, syrup, maple syrup", "🧇": "waffle", "🥣": "cereal, oatmeal, oat, granola, yogurt, yoghurt",
        "🍚": "rice, quinoa", "🍝": "pasta, spaghetti, macaroni, penne", "🍜": "noodle, ramen",
        "🫘": "bean, lentil, chickpea, hummus", "🥫": "canned, can, soup, broth, stock, tuna", "🫙": "mayo, mayonnaise, mustard, sauce, dressing",
        "🌾": "flour, yeast, baking powder, baking soda", "🍯": "honey, sugar", "🧂": "salt, black pepper, seasoning",
        "🫒": "olive, olive oil, oil, vinegar", "🥜": "nut, peanut, peanut butter, almond, almond butter, walnut, pecan, cashew, pistachio",
        "🌮": "taco, taco shell",
        // Meat, fish, dairy and ready meals
        "🥛": "milk, oat milk, almond milk, soy milk, cream, creamer, half and half", "🥚": "egg", "🧀": "cheese, cheddar, mozzarella, parmesan",
        "🧈": "butter, margarine", "🍗": "chicken, turkey, wing", "🥩": "beef, steak, pork, lamb, meat, rib", "🥓": "bacon",
        "🍔": "burger, hamburger, ground beef", "🌭": "hot dog, sausage, brat", "🍖": "ham, deli meat", "🐟": "fish, salmon, cod, tilapia",
        "🦐": "shrimp, prawn", "🦀": "crab", "🍕": "pizza", "🥗": "salad", "🥟": "dumpling, potsticker", "🍣": "sushi", "🧊": "ice", "🍟": "fry, french fry",
        // Treats and drinks
        "🍪": "cookie, cookies, cracker", "🍫": "chocolate, brownie, brownies, cocoa", "🍬": "candy, gum", "🍿": "popcorn, chip, potato chip, tortilla chip, crisp, snack",
        "🍦": "ice cream, frozen yogurt", "🍰": "cake, cheesecake", "🥧": "pie", "🍩": "donut, doughnut", "🧁": "cupcake, muffin",
        "☕️": "coffee, espresso", "🍵": "tea, matcha", "🧃": "juice, orange juice, apple juice, lemonade", "🥤": "soda, cola, coke, pop, soft drink",
        "💧": "water, seltzer, sparkling water", "🍺": "beer", "🍷": "wine",
        // Household
        "🧻": "paper towel, toilet paper, tissue, napkin", "🧼": "soap, hand soap, dish soap", "🧽": "sponge, cleaner, wipe",
        "🧺": "detergent, laundry, laundry detergent, dryer sheet", "🧴": "shampoo, conditioner, lotion, sunscreen, deodorant",
        "🪥": "toothbrush, toothpaste, floss", "🗑️": "trash bag, garbage bag, bin bag", "🔋": "battery", "💡": "light bulb, lightbulb",
        "🍽️": "paper plate, plate, foil, aluminum foil, parchment paper, plastic wrap, ziploc", "🕯️": "candle",
        "👶": "diaper, baby wipe, formula, baby food", "🐶": "dog food, dog treat", "🐱": "cat food, cat litter, litter",
        "💊": "medicine, vitamin, ibuprofen, tylenol, advil", "🩹": "bandage, band aid", "💐": "flower, bouquet", "🎈": "balloon", "🎁": "gift, wrapping paper"
    ]
}
