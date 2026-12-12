// Preguntas traducidas y adaptadas al español (y revisadas) a partir de
// OpenTriviaQA — https://github.com/uberspot/OpenTriviaQA
// Licencia de estas preguntas: Creative Commons Attribution-ShareAlike 4.0
// (https://creativecommons.org/licenses/by-sa/4.0/). Este archivo, como obra
// derivada, se distribuye bajo la misma licencia.
//
// Formato: "## categoría" y luego dificultad|pregunta|correcta|mal|mal|mal

const otqaData = r'''
## historia
3|¿Cuál fue el primer país del mundo en abolir su ejército por Constitución?|Costa Rica|Panamá|Uruguay|Islandia
3|¿Con qué país se unió Polonia en 1569 para formar una gran mancomunidad?|Lituania|Ucrania|Austria|Rusia
2|¿En qué siglo llegaron los europeos a América y a la India rodeando el cabo de Buena Esperanza?|Siglo XV|Siglo XIII|Siglo XVII|Siglo XVI
3|¿Dónde fue la batalla final de la guerra de Indochina entre Francia y Vietnam en 1954?|Dien Bien Phu|Hue|Saigón|Hanói
3|¿Qué operación aliada de noviembre de 1942 buscó controlar Marruecos y Argelia?|Operación Antorcha|Operación Overlord|Operación Barbarroja|Operación León Marino
3|¿Qué poeta italiano del siglo XIV acuñó la idea de una "edad oscura"?|Petrarca|Dante|Boccaccio|Maquiavelo
2|¿Qué civilización de la Mesopotamia del sur se considera la más antigua?|Sumeria|Minoica|Fenicia|Persa
2|¿En qué siglo vivió Sócrates?|Siglo V a. C.|Siglo X a. C.|Siglo II a. C.|Siglo I d. C.
3|¿Quién lideró el levantamiento del gueto de Varsovia en 1943?|Mordejái Anielewicz|Janusz Korczak|Oskar Schindler|Raoul Wallenberg
3|¿Qué rey francés era llamado el Rey Sol?|Luis XIV|Luis XVI|Luis XIII|Luis XV
3|¿En qué mar se libró en 1942 la primera batalla naval donde los barcos nunca se vieron, solo combatieron aviones?|Mar del Coral|Mar de Java|Mar de Filipinas|Mar de la China Meridional
## ciencia
2|Según sus propiedades, ¿cómo se comporta la luz?|Como onda y como partícula|Solo como onda|Solo como partícula|Como un líquido
3|¿Qué tipo de enzimas contienen los lisosomas de las células?|Digestivas|De restricción|Inhibidoras|Fotosintéticas
3|Los pterosaurios voladores y los plesiosaurios marinos, ¿eran dinosaurios?|No, eran otros reptiles|Sí, ambos|Solo los pterosaurios|Solo los plesiosaurios
2|¿Qué representa la ecuación y = mx + b?|Una recta en el plano|Una circunferencia|Una parábola|Una elipse
2|¿Qué porcentaje de la superficie terrestre cubre el agua, aproximadamente?|70 %|50 %|25 %|90 %
3|¿Qué metal aisló Hans Christian Ørsted en 1825, hoy usado en latas?|Aluminio|Estaño|Zinc|Níquel
2|¿Cuáles eran los cuatro sabores básicos según la tradición occidental?|Dulce, salado, ácido y amargo|Dulce, salado, picante y ácido|Dulce, umami, amargo y picante|Salado, amargo, picante y frío
3|¿De qué ave descienden todas las gallinas domésticas?|Del gallo bankiva o gallo rojo de la selva|Del pavo salvaje|Del faisán|De la codorniz
## espacio
3|¿Cómo se llama el punto donde la órbita de un astro cruza el plano de la órbita terrestre?|Nodo|Apogeo|Perigeo|Afelio
1|¿Entre qué planetas está Júpiter?|Marte y Saturno|Venus y la Tierra|Saturno y Urano|Mercurio y Venus
## cuerpo
3|¿A qué órgano se refiere el prefijo médico «ooforo-»?|Al ovario|Al útero|Al músculo|Al abdomen
2|¿Qué enfermedad de los huesos se relaciona con la falta de calcio?|Osteoporosis|Artritis|Escoliosis|Gota
2|¿Qué órganos suelen dañarse con la presión muy alta o la diabetes?|Los riñones|El páncreas solamente|Los pulmones|El bazo
## curiosos
3|¿Cómo se llama el trastorno en el que una persona cree convertirse en lobo?|Licantropía clínica|Lupus|Síndrome de Cotard|Zoopsia
3|¿Qué significa «ikizukuri» en la cocina japonesa?|Preparar el pescado aún vivo|Freír en tempura|Hervir en caldo|Ahumar con té
3|¿Qué significa el nombre del hongo japonés maitake?|Hongo danzante|Nacido de la lluvia|Madre tierra|Amante del alba
3|¿Qué significa «facta non verba» en latín?|Hechos, no palabras|Las palabras vuelan|Nada sin trabajo|Ven, vi, vencí
3|¿Qué fiesta celta se considera origen de Halloween?|Samhain|Beltane|Yule|Imbolc
3|¿Por qué septiembre se llama así si es el mes noveno?|Era el séptimo mes del antiguo calendario romano|Por el emperador Septimio Severo|Porque tiene siete semanas|Por la constelación de Septem
## comida
2|¿En qué país es típica la bebida anisada ouzo?|Grecia|Turquía|Hungría|Croacia
1|¿Cómo se llaman las huevas de esturión saladas?|Caviar|Surimi|Tarama|Paté
3|¿Qué carne lleva el shish taouk, plato árabe?|Pollo|Cordero|Ternera|Pato
3|¿Qué carne cruda se sirve en el plato japonés basashi?|De caballo|De atún|De cerdo|De pato
2|¿Qué significa la palabra árabe «hummus»?|Garbanzo|Pasta|Pan|Aceite
2|¿De qué color es el borsch, la sopa ucraniana?|Rojo intenso|Verde|Amarillo|Blanco
3|¿Qué año fue declarado por la ONU Año Internacional de la Papa?|2008|2004|2012|2001
## literatura
2|¿En qué novela de 1851 aparecen Ahab, Ismael y Queequeg?|Moby Dick|La isla del tesoro|Veinte mil leguas de viaje submarino|Robinson Crusoe
3|¿Qué tres escritores eran llamados "los tres grandes" de la ciencia ficción?|Asimov, Heinlein y Clarke|Asimov, Bradbury y Verne|Wells, Verne y Clarke|Herbert, Dick y Asimov
3|¿Qué nombre nuevo recibe Pulgarcita al final del cuento de Andersen?|Maya|Lily|Bella|Rosa
3|¿En qué tragedia de Shakespeare desaparece el bufón sin explicación en el tercer acto?|El rey Lear|Macbeth|Otelo|Hamlet
2|¿Qué escritora creó a Mary Poppins?|P. L. Travers|Beatrix Potter|Roald Dahl|J. K. Rowling
3|¿Qué escritor francés tenía una abuela esclava afrocaribeña?|Alejandro Dumas|Victor Hugo|Julio Verne|Voltaire
## arte
2|¿Cómo se llamaba el hermano de Van Gogh que lo apoyó toda su vida?|Theo|Paul|Pierre|Hans
3|¿Qué ingrediente unía los pigmentos en la pintura al temple medieval?|Yema de huevo|Aceite de lino|Cera de abejas|Resina de pino
## musica
3|¿Qué tipo de lengüeta tiene el oboe?|Doble|Simple|Triple|No tiene
## cine
3|¿Por interpretar a qué boxeador ganó Robert De Niro el Óscar?|Jake LaMotta|Rocky Marciano|Jack Dempsey|Joe Louis
3|¿Qué película del siglo XXI muestra a Machu Picchu en un viaje del joven Che Guevara?|Diarios de motocicleta|Apocalypto|El laberinto del fauno|La ciudad perdida
## geografia
1|¿De qué colores son las franjas de la bandera de España?|Rojo, amarillo y rojo|Azul, blanco y azul|Rojo, blanco y rojo|Amarillo, rojo y amarillo
3|¿Qué volcán hawaiano tiene un nombre que significa "montaña larga"?|Mauna Loa|Mauna Kea|Kilauea|Haleakala
2|¿Qué aparece en la bandera de Arabia Saudita junto a la inscripción?|Una espada|Una media luna|Una mezquita|Una palmera
2|¿Cómo se llama el pueblo originario de Groenlandia?|Inuit|Sami|Aleutas|Yupik
2|¿En qué país está el monte Kilimanjaro?|Tanzania|Kenia|Uganda|Etiopía
2|¿Qué isla europea comparten dos países, con un conflicto de siglos?|Irlanda|Sicilia|Cerdeña|Islandia
2|¿Cuál de estas islas italianas es la más grande?|Cerdeña|Elba|Capri|Ischia
3|¿Sobre qué río está Praga?|Moldava|Danubio|Elba|Vístula
3|¿Cuál es la segunda ciudad más poblada de Japón, junto a Tokio?|Yokohama|Osaka|Nagoya|Sapporo
1|¿Qué idioma oficial comparten Austria, Liechtenstein y Suiza?|Alemán|Francés|Italiano|Neerlandés
1|¿En qué mar está la isla de Malta?|Mediterráneo|Báltico|Egeo|Mar del Norte
## mitologia
3|¿Quién era la madre de las nueve musas?|Mnemósine|Hera|Urania|Calíope
## cultura
2|¿Cómo se llaman las posturas del yoga?|Asanas|Mantras|Mudras|Chakras
2|¿Qué país estudia la sinología?|China|Japón|Corea|India
3|¿De qué juego de cartas desciende el bridge?|Whist|Póker|Canasta|Escoba
3|¿Qué significa la frase rusa «Dobro pozhalovat»?|Bienvenido|Adiós|Gracias|Perdón
2|¿Qué estudia un filólogo?|Las lenguas y sus textos|Los fósiles|Los astros|Las plantas
## animales
1|¿Qué gran simio de pelo rojizo está amenazado por la tala de selvas?|El orangután|El gorila|El chimpancé|El bonobo
2|¿Qué tipo de animal es el zorro volador de la India?|Un murciélago|Un zorro|Una ardilla|Un primate
3|¿De dónde viene el nombre del monstruo de Gila, un lagarto venenoso?|Del río Gila|De un explorador|De un pueblo indígena|De una montaña mexicana
## naturaleza
3|¿Qué hierba, llamada también flor estrella, tiene cinco pétalos azules?|Borraja|Albahaca|Lavanda|Romero
## inventos
2|¿Quién inventó los recipientes plásticos herméticos Tupperware?|Earl Tupper|Percy Spencer|Willis Carrier|Charles Goodyear
3|¿Quién inventó el parquímetro?|Carlton Magee|Garrett Morgan|Elisha Otis|John Boyd Dunlop
## deportes
2|¿En qué país se hicieron los Juegos Olímpicos de 1928?|Países Bajos|Argentina|Suecia|Bélgica
## mitologia
3|¿Qué capital europea habría fundado Ulises, según la leyenda, tras la guerra de Troya?|Lisboa|Roma|Atenas|Sofía
3|¿Qué es el fuath en la mitología celta?|Un espíritu del agua|Un hombre lobo|Una bruja|Un hada de las flores
## comida
2|¿Qué hortaliza se llama brinjal en la India, de donde es originaria?|La berenjena|El tomate|El pepino|El zapallo
3|¿Con qué se cubre la torta húngara Dobos?|Láminas de caramelo|Virutas de chocolate|Merengue|Crema de castañas
2|¿Qué tipo de plato es la "omelette noruega"?|Un postre|Una sopa|Una ensalada|Un trago
3|¿Qué significa el nombre del plato tailandés pad see ew?|Salteado con salsa de soja|Fideos con carne|Comida triple|Tigre hambriento
## cuerpo
2|¿Por qué se arrugan las yemas de los dedos tras un baño largo?|Es una respuesta del sistema nervioso que contrae vasos sanguíneos|Porque la piel se seca|Porque se pierde grasa|Porque los huesos se achican
2|¿Cómo se llaman los órganos que perdieron su función con la evolución?|Órganos vestigiales|Órganos atrofiados|Órganos obsoletos|Órganos residuales
3|¿Qué aumenta de forma anormal en una hiperplasia?|El número de células|El tamaño de los huesos|La cantidad de sangre|La temperatura
3|¿Qué nombre tiene la vitamina B3?|Niacina|Riboflavina|Biotina|Cobalamina
2|¿En qué articulación están los meniscos más grandes?|La rodilla|La mandíbula|El hombro|La cadera
3|¿A qué parte del cuerpo se refiere el prefijo griego «artro-»?|A las articulaciones|A la cabeza|A la piel|A los huesos
## historia
3|¿Qué república es considerada la más antigua del mundo aún en funcionamiento?|San Marino|Suiza|Islandia|Andorra
3|¿Qué país invadió Italia el 28 de octubre de 1940 desde Albania?|Grecia|Bulgaria|Yugoslavia|Francia
2|¿Qué jefe galo enfrentó a Julio César en el siglo I a. C.?|Vercingétorix|Odoacro|Asdrúbal|Leónidas
3|¿Cuántas personas murieron aproximadamente en la Segunda Guerra Mundial?|Alrededor de 60 millones|Alrededor de 10 millones|Alrededor de 20 millones|Alrededor de 150 millones
3|¿En qué ciudad rusa ocurrió la toma de rehenes en una escuela en 2004?|Beslán|Grozni|Rostov|Kazán
2|¿Qué batalla del 490 a. C., donde Atenas venció a Persia, dio nombre a una carrera olímpica?|Maratón|Termópilas|Salamina|Platea
2|¿Qué ciudad fue capital de Polonia antes que Varsovia?|Cracovia|Gdansk|Poznan|Breslavia
3|¿Quién hirió al papa Juan Pablo II en el atentado de 1981?|Mehmet Ali Agca|Lee Harvey Oswald|Carlos el Chacal|Andreas Baader
3|¿En qué año fue el primer vuelo transatlántico sin escalas, de Alcock y Brown?|1919|1927|1909|1939
2|¿Qué batalla de 1942 se considera el punto de inflexión de la guerra en el Pacífico?|Midway|Iwo Jima|Okinawa|Pearl Harbor
3|¿Quién construyó el primer Templo de Jerusalén según la tradición?|El rey Salomón|El rey David|Herodes|Constantino
## espacio
3|¿Quién hizo la primera caminata espacial, en 1965?|Alekséi Leónov|Yuri Gagarin|John Glenn|Buzz Aldrin
2|¿Qué planeta es llamado "lucero de la tarde"?|Venus|Marte|Júpiter|Mercurio
2|¿Qué planeta es llamado el "gemelo" de la Tierra por su tamaño?|Venus|Marte|Mercurio|Neptuno
2|¿Cuánto mide aproximadamente una unidad astronómica?|150 millones de km|15 millones de km|1.500 millones de km|1 millón de km
## curiosos
3|¿Qué colecciona un tegestólogo?|Posavasos de cerveza|Cucharitas|Etiquetas de vino|Tapitas
3|¿Qué significa estar "azul" (blau sein) en alemán?|Estar borracho|Estar triste|Estar enamorado|Estar enojado
3|¿Qué animal tiene la visión de colores más compleja conocida?|La galera o camarón mantis|La abeja|La paloma|El águila
3|¿A qué le tiene miedo una persona con tafofobia?|A ser enterrada viva|A las arañas|A las agujas|A los gérmenes
3|¿Qué significa literalmente «quiromancia»?|Adivinación por la mano|Secreto de la mano|Lectura del futuro|Estudio de la piel
3|¿Cuál es la única sustancia no metálica común que se expande al congelarse?|El agua|El aceite|El alcohol|La leche
3|¿Qué figura sin pintar dejan las geishas en la nuca al maquillarse?|Una forma de W|Un círculo|Un corazón|Una estrella
3|¿Qué ciudades gemelas están en husos horarios distintos?|Tornio (Finlandia) y Haparanda (Suecia)|Ciudad del Este y Foz de Iguazú|Gibraltar y La Línea|Basilea y Mulhouse
## musica
2|¿Qué villancico se cantó por primera vez en Austria en la Navidad de 1818?|Noche de paz|Navidad, Navidad|Blanca Navidad|Campana sobre campana
2|¿En qué ópera se basa el musical Miss Saigon?|Madama Butterfly|La bohème|Turandot|Aida
2|¿Qué estilo musical nació en Seattle a fines de los 80?|Grunge|Punk|Heavy metal|Blues
3|¿Cómo se iba a llamar originalmente West Side Story?|East Side Story|Romeo en Nueva York|Jets y Sharks|Guerra y amor
## literatura
2|¿Quién escribió Retrato del artista adolescente?|James Joyce|T. S. Eliot|Samuel Beckett|William Faulkner
3|¿Qué novela de Robert Louis Stevenson transcurre en la guerra de las Dos Rosas?|La flecha negra|El señor de Ballantrae|Secuestrado|La isla del tesoro
3|¿Qué novela de Faulkner de 1929 narra la decadencia de la familia Compson?|El ruido y la furia|Luz de agosto|Mientras agonizo|¡Absalón, Absalón!
3|¿En qué novela de Toni Morrison aparece Sethe?|Beloved|El color púrpura|La canción de Salomón|Ojos azules
2|¿Cuál fue la última obra escrita solo por Shakespeare, según la tradición?|La tempestad|Romeo y Julieta|Cuento de invierno|Hamlet
3|¿En qué novela de fantasía viven osos acorazados en Svalbard?|Luces del norte|El león, la bruja y el ropero|El hobbit|Eragon
2|¿En qué novela aparecen Elizabeth Bennet y el señor Darcy?|Orgullo y prejuicio|Cumbres borrascosas|Jane Eyre|Grandes esperanzas
2|¿Qué personaje de Stephen King es una enfermera obsesiva?|Annie Wilkes, de Misery|Carrie White|Dolores Claiborne|Charlie McGee
2|Junto con Julio Verne, ¿quién es considerado padre de la ciencia ficción?|H. G. Wells|George Orwell|Charles Dickens|Mary Shelley
## cine
2|¿Qué director dirigió Amadeus y Atrapado sin salida?|Miloš Forman|Stanley Kubrick|Martin Scorsese|Roman Polanski
2|¿En qué película de Kubrick Malcolm McDowell es Alex?|La naranja mecánica|El resplandor|Barry Lyndon|Nacido para matar
## geografia
2|¿Cuál es la capital de Sudán?|Jartum|Adís Abeba|Nairobi|Omdurmán
2|¿Cuál es la capital más al norte del mundo?|Reikiavik|Oslo|Helsinki|Estocolmo
3|¿A qué país pertenece el enclave de Najicheván?|Azerbaiyán|Armenia|Georgia|Irán
2|¿Cuál es el punto más profundo de los océanos?|La fosa de las Marianas|La fosa de Puerto Rico|La fosa de Java|La fosa de Atacama
2|¿De qué colores es la bandera de la India?|Azafrán, blanco y verde|Rojo, blanco y verde|Azul, blanco y naranja|Verde, amarillo y rojo
3|¿Cuáles son los únicos dos países doblemente sin litoral?|Liechtenstein y Uzbekistán|Suiza y Austria|Bolivia y Paraguay|Nepal y Bután
3|¿En qué península está el volcán Avachinsky, uno de los más activos?|Kamchatka|Crimea|Kola|Yamal
## cultura
2|¿Qué país tiene como lema "Libertad, igualdad, fraternidad"?|Francia|Bélgica|Suiza|Canadá
2|¿Cuál es la lengua materna más hablada en la Unión Europea?|Alemán|Inglés|Francés|Italiano
2|¿Cómo se dice "nieve" en francés?|Neige|Vent|Soleil|Pluie
3|¿Cuál es la residencia oficial del primer ministro de Francia?|El Hôtel Matignon|El Palacio del Elíseo|Versalles|El Louvre
2|¿En qué país se saluda con el wai, juntando las palmas?|Tailandia|India|China|Japón
3|Completá el proverbio chino: "El ___ debe ser tallado antes de ser una gema".|Jade|Diamante|Rubí|Zafiro
3|¿Cuántos chakras principales se reconocen tradicionalmente?|7|5|9|12
2|¿Qué sufijo indica "el que hace algo", como en "pintor"?|-or|-able|-oso|-ción
3|¿Qué es un campanile en arquitectura italiana?|Un campanario separado del templo|Una cúpula|Un claustro|Un arco
## animales
2|¿Cómo se llama la cría del koala y de otros marsupiales?|Joey|Cachorro|Lechón|Ternero
3|¿Qué perro, usado en la policía y el ejército, tiene injusta fama de muy agresivo?|El dóberman|El caniche|El beagle|El golden retriever
1|¿Qué animal africano tiene un cuello larguísimo, come hojas y casi no emite sonidos?|La jirafa|El elefante|La cebra|El camello
## ciencia
2|¿Cómo se llama la energía producida por la caída de agua?|Hidroeléctrica|Geotérmica|Mareomotriz|Nuclear
3|¿Qué matemático es famoso por la teoría de conjuntos y el método de la diagonal?|Georg Cantor|Euler|Gauss|Gödel
## deportes
2|¿Qué país organizó y ganó el primer Mundial de fútbol, en 1930?|Uruguay|Brasil|Italia|Argentina
''';
