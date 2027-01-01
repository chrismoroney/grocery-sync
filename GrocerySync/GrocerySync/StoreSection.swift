//
//  StoreSection.swift
//  GrocerySync
//

import Foundation

/// A part of the store, in the standard order a shopper walks through it. `SectionOrder` can
/// change that order, and is saved with these names, so renaming one loses people's orders.
nonisolated enum StoreSection: String, CaseIterable, Sendable {
    case produce, bakery, meatAndFish, dairy, pantry, frozen, snacksAndDrinks, household, other

    /// The things to get from one section.
    struct Shelf: Identifiable {
        let section: StoreSection
        let items: [GroceryItem]
        var id: StoreSection { section }
    }

    var title: String {
        switch self {
        case .produce: "Produce"
        case .bakery: "Bakery"
        case .meatAndFish: "Meat and fish"
        case .dairy: "Dairy and eggs"
        case .pantry: "Pantry"
        case .frozen: "Frozen"
        case .snacksAndDrinks: "Snacks and drinks"
        case .household: "Household"
        case .other: "Everything else"
        }
    }

    static func section(for name: String) -> StoreSection {
        matcher.match(name) ?? .other
    }

    /// Splits items by section, leaving out empty ones. Items keep their order within a section.
    static func shelves(
        for items: [GroceryItem], in group: GroceryGroup, order: [StoreSection] = allCases, at date: Date = .now
    ) -> [Shelf] {
        let bySection = Dictionary(grouping: items) { item in
            // A swap is what actually has to be found.
            let swap = group.outStatus(of: item, at: date) == .swap ? item.swap : nil
            return section(for: swap ?? item.name)
        }
        return order.compactMap { section in
            bySection[section].map { Shelf(section: section, items: $0) }
        }
    }

    /// Anything can also be bought frozen or canned, and then it's in a different place.
    private static let matcher: ItemNameMatcher<StoreSection> = {
        var catalog: [(value: StoreSection, names: String)] = allCases.map { ($0, $0.names) }
        for section in allCases {
            catalog.append((.frozen, prefixed("frozen", section.names)))
        }
        for section in [StoreSection.produce, .meatAndFish] {
            catalog.append((.pantry, prefixed("canned", section.names)))
        }
        return ItemNameMatcher(catalog)
    }()

    private static func prefixed(_ word: String, _ names: String) -> String {
        names.split(separator: ",").map { "\(word) \($0)" }.joined(separator: ",")
    }

    /// Names that hold another section's word, like "tomato soup", need an entry of their own.
    private var names: String {
        switch self {
        case .produce: """
            produce, fruit, vegetable, veggie, veggies, salad, salad mix, apple, pear, orange, clementine, mandarin, tangerine,
            grapefruit, lemon, lime, banana, plantain, watermelon, melon, cantaloupe, honeydew, grape, strawberry, blueberry,
            blackberry, raspberry, berry, cherry, cranberry, peach, nectarine, apricot, plum, mango, papaya, pineapple,
            coconut, kiwi, pomegranate, fig, date, tomato, eggplant, avocado, pea, snap pea, edamame, broccoli, cauliflower,
            lettuce, butter lettuce, spinach, kale, cabbage, bok choy, chard, arugula, celery, romaine, asparagus, artichoke,
            brussels sprout, sprout, cucumber, zucchini, chili pepper, jalapeno, jalapeño, bell pepper, red pepper, green pepper,
            pepper, corn, sweet corn, carrot, radish, beet, turnip, parsnip, fennel, okra, garlic, onion, shallot, scallion,
            leek, chive, potato, sweet potato, yam, ginger, mushroom, pumpkin, squash, butternut squash, green bean, herb,
            basil, cilantro, parsley, mint, rosemary, thyme, dill, tofu, flower, bouquet
            """
        case .bakery: """
            bakery, bread, garlic bread, banana bread, bread roll, dinner roll, toast, loaf, loaves, sourdough, baguette,
            croissant, bagel, blueberry bagel, bun, hot dog bun, hamburger bun, burger bun, tortilla, corn tortilla,
            flour tortilla, pita, naan, wrap, brioche, muffin, blueberry muffin, chocolate muffin, english muffin, cupcake,
            cake, birthday cake, chocolate cake, carrot cake, cheesecake, strawberry cheesecake, pie, pies, apple pie,
            pumpkin pie, cherry pie, pastry, danish, donut, doughnut, scone
            """
        case .meatAndFish: """
            meat, chicken, chicken breast, turkey, wing, beef, steak, pork, pork chop, lamb, veal, duck, rib, bacon,
            turkey bacon, burger, hamburger, turkey burger, veggie burger, ground beef, ground turkey, mince, meatball, hot dog,
            sausage, brat, bratwurst, chorizo, ham, deli meat, salami, pepperoni, prosciutto, fish, salmon, cod, tilapia,
            halibut, trout, tuna steak, seafood, shrimp, prawn, crab, lobster, scallop, clam, mussel, oyster, sushi
            """
        case .dairy: """
            dairy, milk, oat milk, almond milk, soy milk, rice milk, chocolate milk, strawberry milk, buttermilk, cream,
            sour cream, whipped cream, heavy cream, whipping cream, creamer, coffee creamer, half and half, egg, egg white,
            cheese, cream cheese, cottage cheese, goat cheese, string cheese, cheddar, mozzarella, parmesan, feta, brie,
            ricotta, butter, unsalted butter, margarine, yogurt, yoghurt, greek yogurt, strawberry yogurt, blueberry yogurt,
            raspberry yogurt, peach yogurt, cherry yogurt, vanilla yogurt, coconut yogurt, strawberry yoghurt,
            blueberry yoghurt, raspberry yoghurt, vanilla yoghurt, coconut yoghurt, kefir, hummus
            """
        case .pantry: """
            canned, can, tin, tinned, soup, tomato soup, chicken soup, chicken noodle soup, mushroom soup, vegetable soup,
            potato soup, onion soup, cream of mushroom, cream of chicken, broth, chicken broth, beef broth, vegetable broth,
            stock, chicken stock, beef stock, vegetable stock, fish stock, bouillon, bouillon cube, chicken bouillon,
            tuna, sardine, anchovy, bean, refried bean, lentil, chickpea, rice, quinoa, couscous, pasta, spaghetti, macaroni,
            mac and cheese, macaroni and cheese, penne, lasagna noodle, noodle, egg noodle, rice noodle, ramen, chicken ramen,
            cereal, oatmeal, oat, granola, corn flake, pancake mix, waffle mix, cake mix, brownie mix, muffin mix, cookie mix,
            syrup, maple syrup, chocolate syrup, flour, almond flour, coconut flour, corn flour, cornmeal, cornstarch, corn starch,
            corn syrup, yeast, baking powder, baking soda, sugar, honey, chocolate chip, baking chocolate, cocoa, cocoa powder,
            vanilla, vanilla extract, almond extract, gelatin, sprinkle, frosting, breadcrumb, bread crumb, crouton, stuffing,
            salt, black pepper, peppercorn, pepper flake, red pepper flake, cayenne pepper, chili powder, chili flake, chili,
            seasoning, taco seasoning, spice, pumpkin spice, cinnamon, oregano, cumin, paprika, turmeric, garlic powder,
            garlic salt, onion powder, onion soup mix, ground ginger, oil, olive oil, vegetable oil, coconut oil, avocado oil,
            sesame oil, vinegar, wine vinegar, red wine vinegar, white wine vinegar, rice vinegar, apple cider vinegar, olive,
            pickle, caper, sauce, tomato sauce, tomato paste, tomato puree, sun dried tomato, pasta sauce, pizza sauce,
            marinara, pesto, salsa, ketchup, tomato ketchup, mayo, mayonnaise, mustard, hot sauce, chili sauce, sriracha,
            soy sauce, fish sauce, oyster sauce, steak sauce, barbecue sauce, cranberry sauce, apple sauce, applesauce,
            alfredo sauce, cheese sauce, gravy, dressing, salad dressing, relish, coconut milk, coconut cream, condensed milk,
            evaporated milk, powdered milk, milk powder, lemon juice, lime juice, pumpkin puree, pie filling, jam, jelly,
            strawberry jam, raspberry jam, blueberry jam, apricot jam, strawberry jelly, grape jelly, marmalade,
            orange marmalade, peanut butter, almond butter, cashew butter, nut butter, apple butter, nutella, taco shell, taco
            """
        case .frozen: """
            frozen, ice, ice cube, ice pack, ice cream, strawberry ice cream, chocolate ice cream, raspberry ice cream,
            blueberry ice cream, pineapple ice cream, coconut ice cream, ice cream sandwich, frozen yogurt, frozen yoghurt,
            frozen strawberry yogurt, gelato, sorbet, raspberry sorbet, strawberry sorbet, sherbet, orange sherbet,
            popsicle, ice pop, pizza, pepperoni pizza, cheese pizza, chicken pizza, waffle, blueberry waffle, fry, french fry,
            sweet potato fry, tater tot, hash brown, chicken nugget, nugget, chicken tender, chicken finger, fish stick,
            fish finger, dumpling, potsticker, egg roll, spring roll, pizza roll, burrito, puff pastry
            """
        case .snacksAndDrinks: """
            snack, fruit snack, cookie, cookies, chocolate chip cookie, peanut butter cookie, oatmeal cookie, cracker,
            graham cracker, cheese cracker, chocolate, chocolate bar, milk chocolate, brownie, brownies, candy, gum, mint gum,
            marshmallow, popcorn, pretzel, chip, potato chip, tortilla chip, corn chip, banana chip, pita chip, crisp,
            potato crisp, rice cake, granola bar, protein bar, cereal bar, trail mix, beef jerky, turkey jerky, jerky,
            peanut butter cup, nut, mixed nut, peanut, almond, walnut, pecan, cashew, pistachio, raisin, dried fruit,
            dried mango, dried cranberry, dried apricot, coffee, coffee bean, iced coffee, espresso, espresso bean, tea,
            iced tea, green tea, mint tea, peppermint tea, ginger tea, lemon tea, matcha, hot chocolate, hot cocoa,
            juice, orange juice, apple juice, grape juice, cranberry juice, pineapple juice, grapefruit juice, tomato juice,
            vegetable juice, cherry juice, mango juice, carrot juice, fruit juice, apple cider, lemonade, strawberry lemonade,
            smoothie, smoothies, strawberry smoothie, soda, orange soda, grape soda, cream soda, club soda, cola, coke, cherry coke,
            pop, soft drink, drink, energy drink, sports drink, ginger ale, ginger beer, root beer, tonic water, water,
            coconut water, lemon water, seltzer, sparkling water, kombucha, beer, wine, cooking wine, champagne, prosecco, cider,
            vodka, whiskey, gin, rum, tequila
            """
        case .household: """
            paper towel, toilet paper, tissue, napkin, soap, hand soap, dish soap, dishwasher tablet, dishwasher pod, sponge,
            cleaner, glass cleaner, wipe, bleach, detergent, laundry, laundry detergent, dryer sheet, fabric softener,
            shampoo, conditioner, coconut shampoo, body wash, lotion, body butter, sunscreen, deodorant, shaving cream,
            hand cream, face cream, razor, cotton ball, cotton swab, tampon, toothbrush, toothpaste, mint toothpaste,
            mouthwash, floss, chapstick, lip balm, trash bag, garbage bag, bin bag, sandwich bag, freezer bag, ziploc,
            battery, light bulb, lightbulb, paper plate, plate, paper cup, plastic cup, foil, aluminum foil, tin foil,
            parchment paper, wax paper, plastic wrap, cling film, coffee filter, water filter, candle, diaper, baby wipe,
            formula, baby formula, baby food, dog food, dog treat, cat food, cat treat, cat litter, litter, bird seed,
            medicine, vitamin, ibuprofen, tylenol, advil, cough drop, bandage, band aid, balloon, gift, gift wrap, gift card,
            wrapping paper, birthday card
            """
        case .other: ""
        }
    }
}
