import Foundation

/// Four scripts written the way a model writes them: they use only names, parts and relations.
enum ShowDesignFixtures {
    static let all: [(name: String, json: String)] = [
        ("jet-engine", jetEngine), ("mrna-vaccine", mrnaVaccine), ("llm-next-word", llm), ("seasons", seasons),
    ]

    static let jetEngine = #"""
    {"title":"A jet engine pushes a plane by throwing air backwards","subtitle":"How does a jet engine work?","language":"en","beats":[
    {"id":"b1","say":"A jet engine gulps air at the front and throws it out of the back much faster. The plane is pushed the other way.","layout":"hero",
     "items":[{"id":"engine","ink":{"glyph":"jetEngine"},"name":"A jet engine"}],
     "relations":[{"kind":"pushesLeft","from":"thrust","to":"engine","anchorWord":"pushed"}],
     "labels":[{"target":"thrust","text":"plane goes forward","anchorWord":"pushed"}],
     "moves":[{"target":"engine","kind":"stream","part":"exhaust","toward":"right","anchorWord":"back"}]},
    {"id":"b2","say":"First a big fan and a row of spinning blades squeeze the air into a tiny space, so it becomes hot and dense.","layout":"hero",
     "labels":[{"target":"engine","part":"fan","text":"1. fan sucks air in","anchorWord":"fan"},{"target":"engine","part":"compressor","text":"2. blades squeeze it","anchorWord":"squeeze"}]},
    {"id":"b3","say":"Then fuel is sprayed into that squeezed air and burns. The gas swells violently and rushes toward the back.","layout":"hero",
     "items":[{"id":"fuel","ink":{"glyph":"waterDrop"},"name":"Fuel","role":"energy","anchorWord":"fuel","above":"combustor"}],
     "relations":[{"kind":"flowsTo","from":"fuel","to":"engine","toPart":"combustor","anchorWord":"sprayed"}],
     "labels":[{"target":"engine","part":"combustor","text":"3. fuel burns here","anchorWord":"burns"}]},
    {"id":"b4","say":"On the way out, the hot gas spins a turbine, and the turbine turns the fan and blades at the front.","layout":"hero",
     "labels":[{"target":"engine","part":"turbine","text":"4. gas spins a turbine","anchorWord":"turbine"}],
     "moves":[{"target":"engine","kind":"stream","part":"exhaust","toward":"right"}]},
    {"id":"b5","say":"Remember four words: suck, squeeze, bang and blow. Throwing air backwards is what drives the plane forwards.","layout":"hero",
     "relations":[{"kind":"pushesLeft","from":"thrust","to":"engine","anchorWord":"forwards"}],
     "labels":[{"target":"engine","text":"suck, squeeze, bang, blow","anchorWord":"suck"}],
     "moves":[{"target":"engine","kind":"stream","part":"exhaust","toward":"right"}]}
    ]}
    """#

    static let mrnaVaccine = #"""
    {"title":"An mRNA vaccine teaches your cells to show a fake target","subtitle":"How do mRNA vaccines work?","language":"en","beats":[
    {"id":"b1","say":"An mRNA vaccine gives your cells a recipe, not a virus. Your own cells then build one harmless piece of it.","layout":"hero",
     "items":[{"id":"cell","ink":{"glyph":"cell"},"name":"One of your cells"},{"id":"shot","ink":{"glyph":"syringe"},"name":"The vaccine","anchorWord":"vaccine"}],
     "relations":[{"kind":"flowsTo","from":"shot","to":"cell","anchorWord":"gives"}],
     "labels":[{"target":"shot","text":"carries a recipe","anchorWord":"recipe"},{"target":"cell","text":"your cell","anchorWord":"cells"}]},
    {"id":"b2","say":"The recipe is a strand of mRNA, wrapped in a tiny bubble of fat that lets it slip into the cell.","layout":"hero",
     "items":[{"id":"recipe","ink":{"glyph":"mrna"},"name":"The mRNA recipe","role":"flow","anchorWord":"mRNA","at":{"item":"cell","part":"cytoplasm","place":"in"}}],
     "labels":[{"target":"recipe","text":"mRNA: the recipe","anchorWord":"mRNA"}]},
    {"id":"b3","say":"A tiny factory called a ribosome reads the recipe and builds the spike, one harmless part of the virus.","layout":"hero",
     "items":[{"id":"factory","ink":{"glyph":"ribosome"},"name":"A ribosome","anchorWord":"ribosome","at":{"item":"cell","part":"mitochondrion2","place":"in"}},
              {"id":"spike","ink":{"glyph":"spikeProtein"},"name":"A spike protein","role":"energy","anchorWord":"spike"}],
     "relations":[{"kind":"causes","from":"cell","to":"spike","anchorWord":"builds"}],
     "labels":[{"target":"factory","text":"ribosome builds it","anchorWord":"ribosome"},{"target":"spike","text":"a spike, harmless","anchorWord":"spike"}]},
    {"id":"b4","say":"Your immune system spots the strange spike and makes antibodies, shaped to grab exactly that piece.","layout":"hero",
     "items":[{"id":"antibody","ink":{"glyph":"antibody"},"name":"An antibody","role":"flow","anchorWord":"antibodies"}],
     "relations":[{"kind":"causes","from":"spike","to":"antibody","anchorWord":"makes"}],
     "labels":[{"target":"antibody","text":"antibodies learn it","anchorWord":"antibodies"}],
     "moves":[{"target":"antibody","kind":"pulse","anchorWord":"antibodies"}]},
    {"id":"b5","say":"The recipe soon breaks down, but the memory stays. If the real virus arrives, your defences are ready.","layout":"hero",
     "labels":[{"target":"cell","text":"recipe gone, memory stays","anchorWord":"memory"}],
     "moves":[{"target":"recipe","kind":"vanish","anchorWord":"recipe"}]}
    ]}
    """#

    static let llm = #"""
    {"title":"A language model guesses the next word, again and again","subtitle":"How does an LLM predict the next word?","language":"en","beats":[
    {"id":"b1","say":"A language model has one job: given some words, guess which word is likely to come next.","layout":"hero",
     "items":[{"id":"model","ink":{"glyph":"network"},"name":"The model","role":"flow"},{"id":"words","ink":{"glyph":"tokenBlock"},"name":"Your words","anchorWord":"words","words":["THE","CAT","SAT","ON","THE"]}],
     "relations":[{"kind":"flowsTo","from":"words","to":"model","anchorWord":"guess"}],
     "labels":[{"target":"words","text":"your words go in","anchorWord":"words"},{"target":"model","text":"the model","anchorWord":"model"}]},
    {"id":"b2","say":"It cuts your text into small pieces called tokens and turns each token into a list of numbers.","layout":"hero",
     "labels":[{"target":"words","text":"cut into tokens, then numbers","anchorWord":"tokens"}]},
    {"id":"b3","say":"Those numbers pass through many layers, where every word looks at the others to work out what they mean together.","layout":"hero",
     "labels":[{"target":"model","text":"each word checks the others","anchorWord":"looks"}],
     "moves":[{"target":"model","kind":"pulse","anchorWord":"layers"},{"target":"words","kind":"link","anchorWord":"looks"}]},
    {"id":"b4","say":"Out comes a score for every possible word. After the cat sat on the, the word mat scores far above banana.","layout":"hero",
     "items":[{"id":"scores","ink":{"plot":{"kind":"bar","xLabel":"next word","yLabel":"example","categories":["mat","sofa","roof"],"series":[{"name":"","role":"energy","samples":[{"x":1,"y":62},{"x":2,"y":21},{"x":3,"y":9}]}]}},"name":"Scores for the next word","role":"energy","anchorWord":"score"}],
     "relations":[{"kind":"flowsTo","from":"model","to":"scores","anchorWord":"comes"}],
     "labels":[{"target":"model","text":"mat scores highest","anchorWord":"mat"}]},
    {"id":"b5","say":"It picks a word, adds it to your text, and starts over. That simple loop writes whole answers.","layout":"hero",
     "relations":[{"kind":"flowsTo","from":"scores","to":"words","word":"MAT","anchorWord":"adds"}],
     "labels":[{"target":"model","text":"guess, add, repeat","anchorWord":"loop"}],
     "moves":[{"target":"model","kind":"pulse"}]}
    ]}
    """#

    static let seasons = #"""
    {"title":"Seasons happen because the Earth leans, not because of distance","subtitle":"Why do the seasons happen?","language":"en","beats":[
    {"id":"b1","say":"Seasons come from the tilt of the Earth. It leans to one side as it travels round the Sun.","layout":"hero",
     "items":[{"id":"earth","ink":{"glyph":"tiltedEarth"},"name":"The tilted Earth","anchorWord":"Earth"},{"id":"sun","ink":{"glyph":"sun"},"name":"The Sun","role":"energy","anchorWord":"Sun"}],
     "labels":[{"target":"earth","part":"pole","text":"the axis leans","anchorWord":"tilt"},{"target":"sun","text":"the Sun","anchorWord":"Sun"}]},
    {"id":"b2","say":"In June the north leans toward the Sun, so sunlight hits it steeply and warms the ground strongly.","layout":"rays",
     "relations":[{"kind":"flowsTo","from":"sun","to":"earth","toPart":"north","anchorWord":"sunlight"}],
     "labels":[{"target":"earth","part":"north","text":"June: north gets direct light","anchorWord":"north"}]},
    {"id":"b3","say":"At the same time the south leans away. Its light arrives at a slant, spread thin, so it is winter there.","layout":"rays",
     "relations":[{"kind":"flowsTo","from":"sun","to":"earth","toPart":"south","anchorWord":"light"}],
     "labels":[{"target":"earth","part":"south","text":"south: slanted light, winter","anchorWord":"south"}]},
    {"id":"b4","say":"Surprise: in January the Earth is actually closest to the Sun, and the north is still freezing.","layout":"rays",
     "items":[{"id":"sunJan","ink":{"glyph":"sun"},"name":"The January Sun","role":"energy","anchorWord":"January"}],
     "relations":[{"kind":"flowsTo","from":"sunJan","to":"earth","toPart":"south","anchorWord":"closest"}],
     "labels":[{"target":"earth","text":"January: closest, yet cold","anchorWord":"January"}],
     "moves":[{"target":"sun","kind":"vanish","anchorWord":"January"}]},
    {"id":"b5","say":"Remember: it is the lean, not the distance. Six months later the north leans away and the seasons swap.","layout":"hero",
     "labels":[{"target":"earth","text":"tilt makes seasons","anchorWord":"lean"}]}
    ]}
    """#

    static let llmFrench = #"""
    {"title":"Un modèle de langage devine le mot suivant, encore et encore","subtitle":"Comment un LLM prédit-il le mot suivant ?","language":"fr","beats":[
    {"id":"b1","say":"Un modèle de langage a une seule tâche : à partir de quelques mots, deviner le mot qui suit.","layout":"hero",
     "items":[{"id":"model","ink":{"glyph":"network"},"name":"Le modèle","role":"flow"},{"id":"words","ink":{"glyph":"tokenBlock"},"name":"Vos mots","anchorWord":"mots","words":["LE","CHAT","EST","SUR","LE"]}],
     "relations":[{"kind":"flowsTo","from":"words","to":"model","anchorWord":"deviner"}],
     "labels":[{"target":"words","text":"vos mots entrent","anchorWord":"mots"},{"target":"model","text":"le modèle","anchorWord":"modèle"}]},
    {"id":"b2","say":"Il coupe votre texte en petits morceaux, les jetons, et change chaque jeton en une liste de nombres.","layout":"hero",
     "labels":[{"target":"words","text":"des jetons, puis des nombres","anchorWord":"jetons"}]},
    {"id":"b3","say":"Ces nombres traversent de nombreuses couches, où chaque mot regarde les autres pour saisir le sens.","layout":"hero",
     "labels":[{"target":"model","text":"chaque mot lit les autres","anchorWord":"regarde"}],
     "moves":[{"target":"model","kind":"pulse","anchorWord":"couches"},{"target":"words","kind":"link","anchorWord":"regarde"}]},
    {"id":"b4","say":"Il en sort un score pour chaque mot possible. Après le chat est sur le, le mot tapis dépasse de loin banane.","layout":"hero",
     "items":[{"id":"scores","ink":{"plot":{"kind":"bar","xLabel":"mot suivant","yLabel":"exemple","categories":["tapis","sofa","toit"],"series":[{"name":"","role":"energy","samples":[{"x":1,"y":62},{"x":2,"y":21},{"x":3,"y":9}]}]}},"name":"Scores du mot suivant","role":"energy","anchorWord":"score"}],
     "relations":[{"kind":"flowsTo","from":"model","to":"scores","anchorWord":"sort"}],
     "labels":[{"target":"model","text":"tapis arrive en tête","anchorWord":"tapis"}]},
    {"id":"b5","say":"Il choisit un mot, l’ajoute à votre texte et recommence. Cette simple boucle écrit des réponses entières.","layout":"hero",
     "relations":[{"kind":"flowsTo","from":"scores","to":"words","word":"TAPIS","anchorWord":"ajoute"}],
     "labels":[{"target":"model","text":"deviner, ajouter, répéter","anchorWord":"boucle"}],
     "moves":[{"target":"model","kind":"pulse"}]}
    ]}
    """#

    static let seasonsFrench = #"""
    {"title":"Les saisons viennent de l’inclinaison de la Terre, pas de la distance","subtitle":"Pourquoi y a-t-il des saisons ?","language":"fr","beats":[
    {"id":"b1","say":"Les saisons viennent de l’inclinaison de la Terre. Elle penche d’un côté pendant qu’elle tourne autour du Soleil.","layout":"hero",
     "items":[{"id":"earth","ink":{"glyph":"tiltedEarth"},"name":"La Terre inclinée","anchorWord":"Terre"},{"id":"sun","ink":{"glyph":"sun"},"name":"Le Soleil","role":"energy","anchorWord":"Soleil"}],
     "labels":[{"target":"earth","part":"pole","text":"l’axe penche","anchorWord":"inclinaison"},{"target":"sun","text":"le Soleil","anchorWord":"Soleil"}]},
    {"id":"b2","say":"En juin, le nord penche vers le Soleil : la lumière y tombe presque droit et chauffe fort le sol.","layout":"rays",
     "relations":[{"kind":"flowsTo","from":"sun","to":"earth","toPart":"north","anchorWord":"lumière"}],
     "labels":[{"target":"earth","part":"north","text":"juin : lumière directe au nord","anchorWord":"nord"}]},
    {"id":"b3","say":"Au même moment, le sud penche à l’opposé. La lumière y arrive en biais, étalée : c’est l’hiver.","layout":"rays",
     "relations":[{"kind":"flowsTo","from":"sun","to":"earth","toPart":"south","anchorWord":"lumière"}],
     "labels":[{"target":"earth","part":"south","text":"sud : lumière en biais, hiver","anchorWord":"sud"}]},
    {"id":"b4","say":"Surprise : en janvier, la Terre est au plus près du Soleil, et pourtant le nord gèle.","layout":"rays",
     "items":[{"id":"sunJan","ink":{"glyph":"sun"},"name":"Le Soleil de janvier","role":"energy","anchorWord":"janvier"}],
     "relations":[{"kind":"flowsTo","from":"sunJan","to":"earth","toPart":"south","anchorWord":"près"}],
     "labels":[{"target":"earth","text":"janvier : tout près, et froid","anchorWord":"janvier"}],
     "moves":[{"target":"sun","kind":"vanish","anchorWord":"janvier"}]},
    {"id":"b5","say":"À retenir : c’est l’inclinaison, pas la distance. Six mois plus tard, les saisons s’inversent.","layout":"hero",
     "labels":[{"target":"earth","text":"l’inclinaison fait les saisons","anchorWord":"inclinaison"}]}
    ]}
    """#

    /// The two scripts whose words the French sheets are checked with.
    static let french: [(name: String, json: String)] = [("llm-next-word", llmFrench), ("seasons", seasonsFrench)]
}
