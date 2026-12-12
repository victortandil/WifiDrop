// Tablas de datos para Sabelotodo: cada fila da una o dos preguntas.
// Ver TriviaBank._tables para el formato.

const tablesData = r'''
## literatura
@¿Quién escribió «{k}»?|¿Cuál de estas obras escribió {v}?|2
Cien años de soledad|Gabriel García Márquez|1|lat
El amor en los tiempos del cólera|Gabriel García Márquez|2|lat
Crónica de una muerte anunciada|Gabriel García Márquez|2|lat
La casa de los espíritus|Isabel Allende|2|lat
La ciudad y los perros|Mario Vargas Llosa|2|lat
Conversación en La Catedral|Mario Vargas Llosa|3|lat
La fiesta del Chivo|Mario Vargas Llosa|3|lat
Pedro Páramo|Juan Rulfo|2|lat
El llano en llamas|Juan Rulfo|3|lat
La muerte de Artemio Cruz|Carlos Fuentes|3|lat
El laberinto de la soledad|Octavio Paz|3|lat
Rayuela|Julio Cortázar|1|arg
Bestiario|Julio Cortázar|2|arg
Historias de cronopios y de famas|Julio Cortázar|2|arg
Ficciones|Jorge Luis Borges|1|arg
El Aleph|Jorge Luis Borges|1|arg
El hacedor|Jorge Luis Borges|3|arg
El túnel|Ernesto Sabato|1|arg
Sobre héroes y tumbas|Ernesto Sabato|2|arg
Abaddón el exterminador|Ernesto Sabato|3|arg
La invención de Morel|Adolfo Bioy Casares|2|arg
El juguete rabioso|Roberto Arlt|2|arg
Los siete locos|Roberto Arlt|2|arg
Martín Fierro|José Hernández|1|arg
Facundo|Domingo F. Sarmiento|1|arg
Amalia|José Mármol|3|arg
Don Segundo Sombra|Ricardo Güiraldes|2|arg
Adán Buenosayres|Leopoldo Marechal|3|arg
El beso de la mujer araña|Manuel Puig|2|arg
Boquitas pintadas|Manuel Puig|3|arg
Respiración artificial|Ricardo Piglia|3|arg
Plata quemada|Ricardo Piglia|3|arg
Operación masacre|Rodolfo Walsh|2|arg
Santa Evita|Tomás Eloy Martínez|3|arg
Cuentos de amor, de locura y de muerte|Horacio Quiroga|2|arg
Cuentos de la selva|Horacio Quiroga|1|arg
Las viudas de los jueves|Claudia Piñeiro|3|arg
Nuestra parte de noche|Mariana Enriquez|3|arg
Distancia de rescate|Samanta Schweblin|3|arg
El entenado|Juan José Saer|3|arg
Don Quijote de la Mancha|Miguel de Cervantes|1|esp
Novelas ejemplares|Miguel de Cervantes|3|esp
La vida es sueño|Pedro Calderón de la Barca|2|esp
Fuenteovejuna|Lope de Vega|2|esp
La Celestina|Fernando de Rojas|3|esp
Bodas de sangre|Federico García Lorca|2|esp
Romancero gitano|Federico García Lorca|2|esp
Platero y yo|Juan Ramón Jiménez|2|esp
La colmena|Camilo José Cela|3|esp
Niebla|Miguel de Unamuno|3|esp
Luces de bohemia|Ramón del Valle-Inclán|3|esp
Campos de Castilla|Antonio Machado|3|esp
Rimas|Gustavo Adolfo Bécquer|2|esp
Hamlet|William Shakespeare|1|ing
Macbeth|William Shakespeare|1|ing
Otelo|William Shakespeare|2|ing
El rey Lear|William Shakespeare|2|ing
Sueño de una noche de verano|William Shakespeare|2|ing
Orgullo y prejuicio|Jane Austen|2|ing
Sentido y sensibilidad|Jane Austen|3|ing
Jane Eyre|Charlotte Brontë|2|ing
Cumbres borrascosas|Emily Brontë|2|ing
Oliver Twist|Charles Dickens|2|ing
Grandes esperanzas|Charles Dickens|2|ing
Canción de Navidad|Charles Dickens|2|ing
Frankenstein|Mary Shelley|1|ing
Drácula|Bram Stoker|1|ing
El retrato de Dorian Gray|Oscar Wilde|2|ing
1984|George Orwell|1|ing
Rebelión en la granja|George Orwell|1|ing
Un mundo feliz|Aldous Huxley|2|ing
El señor de las moscas|William Golding|3|ing
El señor de los anillos|J. R. R. Tolkien|1|ing
El hobbit|J. R. R. Tolkien|1|ing
Ulises|James Joyce|3|ing
La señora Dalloway|Virginia Woolf|3|ing
Robinson Crusoe|Daniel Defoe|2|ing
Los viajes de Gulliver|Jonathan Swift|2|ing
La isla del tesoro|Robert Louis Stevenson|2|ing
El extraño caso del doctor Jekyll y míster Hyde|Robert Louis Stevenson|2|ing
El libro de la selva|Rudyard Kipling|2|ing
Alicia en el país de las maravillas|Lewis Carroll|1|ing
Peter Pan|J. M. Barrie|2|ing
La guerra de los mundos|H. G. Wells|2|ing
La máquina del tiempo|H. G. Wells|2|ing
Moby Dick|Herman Melville|2|usa
Las aventuras de Tom Sawyer|Mark Twain|2|usa
Las aventuras de Huckleberry Finn|Mark Twain|2|usa
El gran Gatsby|F. Scott Fitzgerald|2|usa
El viejo y el mar|Ernest Hemingway|2|usa
Por quién doblan las campanas|Ernest Hemingway|3|usa
Adiós a las armas|Ernest Hemingway|3|usa
Las uvas de la ira|John Steinbeck|3|usa
De ratones y hombres|John Steinbeck|3|usa
El guardián entre el centeno|J. D. Salinger|2|usa
Matar a un ruiseñor|Harper Lee|2|usa
Fahrenheit 451|Ray Bradbury|2|usa
Crónicas marcianas|Ray Bradbury|2|usa
Yo, robot|Isaac Asimov|2|usa
Fundación|Isaac Asimov|2|usa
Dune|Frank Herbert|2|usa
It|Stephen King|2|usa
El resplandor|Stephen King|2|usa
Mujercitas|Louisa May Alcott|2|usa
La cabaña del tío Tom|Harriet Beecher Stowe|3|usa
Hojas de hierba|Walt Whitman|3|usa
Lolita|Vladimir Nabokov|3|usa
Guerra y paz|León Tolstói|2|rus
Ana Karénina|León Tolstói|2|rus
Crimen y castigo|Fiódor Dostoievski|2|rus
Los hermanos Karamázov|Fiódor Dostoievski|2|rus
El idiota|Fiódor Dostoievski|3|rus
Almas muertas|Nikolái Gógol|3|rus
Doctor Zhivago|Borís Pasternak|3|rus
El maestro y Margarita|Mijaíl Bulgákov|3|rus
Los miserables|Victor Hugo|1|fra
Nuestra Señora de París|Victor Hugo|2|fra
Los tres mosqueteros|Alejandro Dumas|1|fra
El conde de Montecristo|Alejandro Dumas|2|fra
Madame Bovary|Gustave Flaubert|2|fra
Rojo y negro|Stendhal|3|fra
Germinal|Émile Zola|3|fra
El extranjero|Albert Camus|2|fra
La peste|Albert Camus|2|fra
El principito|Antoine de Saint-Exupéry|1|fra
La vuelta al mundo en ochenta días|Julio Verne|1|fra
Viaje al centro de la Tierra|Julio Verne|1|fra
De la Tierra a la Luna|Julio Verne|2|fra
Cándido|Voltaire|3|fra
La metamorfosis|Franz Kafka|1|eur
El proceso|Franz Kafka|2|eur
La montaña mágica|Thomas Mann|3|eur
Siddhartha|Hermann Hesse|2|eur
El lobo estepario|Hermann Hesse|3|eur
El perfume|Patrick Süskind|2|eur
La historia interminable|Michael Ende|2|eur
Momo|Michael Ende|2|eur
El nombre de la rosa|Umberto Eco|2|eur
La divina comedia|Dante Alighieri|1|eur
El decamerón|Giovanni Boccaccio|3|eur
El diario de Ana Frank|Ana Frank|1|eur
La Odisea|Homero|1|ant
La Ilíada|Homero|1|ant
La Eneida|Virgilio|2|ant
Edipo rey|Sófocles|2|ant
Antígona|Sófocles|2|ant
Las metamorfosis|Ovidio|3|ant
La república|Platón|2|ant
Ensayo sobre la ceguera|José Saramago|2|eur
Memorial del convento|José Saramago|3|eur
El alquimista|Paulo Coelho|1|lat
Libro del desasosiego|Fernando Pessoa|3|eur
Veinte poemas de amor y una canción desesperada|Pablo Neruda|1|lat
Canto general|Pablo Neruda|2|lat
Desolación|Gabriela Mistral|3|lat
Azul...|Rubén Darío|3|lat
Versos sencillos|José Martí|2|lat
Los de abajo|Mariano Azuela|3|lat
Doña Bárbara|Rómulo Gallegos|3|lat
Yo el Supremo|Augusto Roa Bastos|3|lat
La tregua|Mario Benedetti|2|lat
Como agua para chocolate|Laura Esquivel|2|lat
Harry Potter y la piedra filosofal|J. K. Rowling|1|ing
Las crónicas de Narnia|C. S. Lewis|1|ing
Charlie y la fábrica de chocolate|Roald Dahl|1|ing
Matilda|Roald Dahl|2|ing
Juego de tronos|George R. R. Martin|2|usa
El código Da Vinci|Dan Brown|2|usa
Asesinato en el Orient Express|Agatha Christie|2|ing
Estudio en escarlata|Arthur Conan Doyle|2|ing
El perro de los Baskerville|Arthur Conan Doyle|2|ing
Colmillo blanco|Jack London|2|usa
La llamada de lo salvaje|Jack London|3|usa
Corazón|Edmondo De Amicis|2|eur
Sandokán: Los tigres de Mompracem|Emilio Salgari|2|eur
Heidi|Johanna Spyri|2|eur
Bambi|Felix Salten|3|eur
Las aventuras de Pinocho|Carlo Collodi|2|eur
## arte
@¿Quién pintó «{k}»?|¿Cuál de estas obras pintó {v}?|2
La Gioconda|Leonardo da Vinci|1|ren
La última cena|Leonardo da Vinci|1|ren
La dama del armiño|Leonardo da Vinci|3|ren
El nacimiento de Venus|Sandro Botticelli|2|ren
La primavera|Sandro Botticelli|3|ren
La creación de Adán|Miguel Ángel|1|ren
El juicio final de la Capilla Sixtina|Miguel Ángel|2|ren
La escuela de Atenas|Rafael|2|ren
Venus de Urbino|Tiziano|3|ren
El jardín de las delicias|El Bosco|2|fla
El matrimonio Arnolfini|Jan van Eyck|3|fla
Los cazadores en la nieve|Pieter Brueghel el Viejo|3|fla
La ronda de noche|Rembrandt|2|bar
La lección de anatomía del doctor Tulp|Rembrandt|3|bar
La joven de la perla|Johannes Vermeer|2|bar
La lechera|Johannes Vermeer|3|bar
Las meninas|Diego Velázquez|1|bar
La rendición de Breda|Diego Velázquez|3|bar
La vocación de san Mateo|Caravaggio|3|bar
Las tres Gracias|Pedro Pablo Rubens|3|bar
El entierro del conde de Orgaz|El Greco|2|bar
La maja desnuda|Francisco de Goya|2|esp
El tres de mayo de 1808|Francisco de Goya|2|esp
Saturno devorando a su hijo|Francisco de Goya|2|esp
La libertad guiando al pueblo|Eugène Delacroix|2|rom
La balsa de la Medusa|Théodore Géricault|3|rom
El caminante sobre el mar de nubes|Caspar David Friedrich|3|rom
Lluvia, vapor y velocidad|William Turner|3|rom
Impresión, sol naciente|Claude Monet|2|imp
Los nenúfares|Claude Monet|1|imp
Baile en el Moulin de la Galette|Pierre-Auguste Renoir|2|imp
La clase de danza|Edgar Degas|2|imp
Almuerzo sobre la hierba|Édouard Manet|2|imp
Un domingo en la Grande Jatte|Georges Seurat|3|imp
La noche estrellada|Vincent van Gogh|1|post
Los girasoles|Vincent van Gogh|1|post
Los comedores de papas|Vincent van Gogh|3|post
Los jugadores de cartas|Paul Cézanne|3|post
¿De dónde venimos? ¿Qué somos? ¿Adónde vamos?|Paul Gauguin|3|post
El grito|Edvard Munch|1|mod
El beso|Gustav Klimt|1|mod
La danza|Henri Matisse|2|mod
Guernica|Pablo Picasso|1|mod
Las señoritas de Avignon|Pablo Picasso|2|mod
La persistencia de la memoria|Salvador Dalí|1|mod
El hijo del hombre|René Magritte|2|mod
La traición de las imágenes|René Magritte|2|mod
Composición con rojo, amarillo y azul|Piet Mondrian|2|mod
Cuadrado negro|Kazimir Malévich|3|mod
Las dos Fridas|Frida Kahlo|2|lat
El hombre controlador del universo|Diego Rivera|3|lat
Nighthawks|Edward Hopper|3|mod
Latas de sopa Campbell|Andy Warhol|1|mod
Número 5, 1948|Jackson Pollock|3|mod
La familia presidencial|Fernando Botero|3|lat
Juanito Laguna va a la ciudad|Antonio Berni|2|arg
Manifestación|Antonio Berni|2|arg
Sin pan y sin trabajo|Ernesto de la Cárcova|2|arg
La vuelta del malón|Ángel Della Valle|3|arg
Un alto en el campo|Prilidiano Pueyrredón|3|arg
Día de trabajo (La Boca)|Benito Quinquela Martín|2|arg
El despertar de la criada|Eduardo Sívori|3|arg
@¿En qué museo está «{k}»?||3
La Gioconda|Museo del Louvre
Las meninas|Museo del Prado
El jardín de las delicias|Museo del Prado
La noche estrellada|MoMA de Nueva York
La ronda de noche|Rijksmuseum de Ámsterdam
La joven de la perla|Mauritshuis de La Haya
El nacimiento de Venus|Galería Uffizi de Florencia
Guernica|Museo Reina Sofía de Madrid
El beso de Klimt|Galería Belvedere de Viena
La persistencia de la memoria|MoMA de Nueva York
@¿A qué movimiento artístico pertenece {k}?||2
Claude Monet|Impresionismo
Pierre-Auguste Renoir|Impresionismo
Edgar Degas|Impresionismo
Salvador Dalí|Surrealismo
René Magritte|Surrealismo
Joan Miró|Surrealismo
Pablo Picasso|Cubismo
Georges Braque|Cubismo
Juan Gris|Cubismo
Henri Matisse|Fauvismo
André Derain|Fauvismo
Caravaggio|Barroco
Rembrandt|Barroco
Diego Velázquez|Barroco
Andy Warhol|Arte pop
Roy Lichtenstein|Arte pop
Jackson Pollock|Expresionismo abstracto
Mark Rothko|Expresionismo abstracto
Edvard Munch|Expresionismo
Ernst Ludwig Kirchner|Expresionismo
Gustav Klimt|Modernismo vienés (Secesión)
Umberto Boccioni|Futurismo
Kazimir Malévich|Suprematismo
Piet Mondrian|Neoplasticismo
Julio Le Parc|Arte cinético
Leonardo da Vinci|Renacimiento
Sandro Botticelli|Renacimiento
Eugène Delacroix|Romanticismo
Gustave Courbet|Realismo
Georges Seurat|Puntillismo
## musica
@¿Quién compuso «{k}»?|¿Cuál de estas obras compuso {v}?|2
La flauta mágica|Wolfgang Amadeus Mozart|2|clas
Pequeña serenata nocturna|Wolfgang Amadeus Mozart|2|clas
Réquiem en re menor|Wolfgang Amadeus Mozart|3|clas
Las bodas de Fígaro|Wolfgang Amadeus Mozart|2|clas
Novena sinfonía (Oda a la alegría)|Ludwig van Beethoven|1|clas
Para Elisa|Ludwig van Beethoven|1|clas
Sonata Claro de luna|Ludwig van Beethoven|2|clas
Quinta sinfonía|Ludwig van Beethoven|1|clas
Las cuatro estaciones|Antonio Vivaldi|1|bar
Tocata y fuga en re menor|Johann Sebastian Bach|2|bar
Conciertos de Brandeburgo|Johann Sebastian Bach|2|bar
El Mesías|Georg Friedrich Händel|2|bar
Música acuática|Georg Friedrich Händel|3|bar
Canon en re mayor|Johann Pachelbel|2|bar
El lago de los cisnes|Piotr Ilich Chaikovski|1|rom
El cascanueces|Piotr Ilich Chaikovski|1|rom
Obertura 1812|Piotr Ilich Chaikovski|3|rom
El danubio azul|Johann Strauss II|2|rom
Marcha nupcial (Sueño de una noche de verano)|Felix Mendelssohn|3|rom
La cabalgata de las valquirias|Richard Wagner|2|rom
Danzas húngaras|Johannes Brahms|3|rom
Canción de cuna (Wiegenlied)|Johannes Brahms|3|rom
Nocturnos para piano|Frédéric Chopin|2|rom
Sueño de amor|Franz Liszt|3|rom
Ave María (Ellens dritter Gesang)|Franz Schubert|3|rom
Sinfonía del Nuevo Mundo|Antonín Dvořák|3|rom
Cuadros de una exposición|Modest Músorgski|3|rom
El vuelo del moscardón|Nikolái Rimski-Kórsakov|2|rom
Scheherezade|Nikolái Rimski-Kórsakov|3|rom
Peer Gynt|Edvard Grieg|3|rom
La traviata|Giuseppe Verdi|2|ope
Aida|Giuseppe Verdi|2|ope
Rigoletto|Giuseppe Verdi|3|ope
Nabucco|Giuseppe Verdi|3|ope
Tosca|Giacomo Puccini|2|ope
La bohème|Giacomo Puccini|2|ope
Madama Butterfly|Giacomo Puccini|2|ope
Turandot|Giacomo Puccini|2|ope
Carmen|Georges Bizet|1|ope
El barbero de Sevilla|Gioachino Rossini|2|ope
Guillermo Tell|Gioachino Rossini|3|ope
Bolero|Maurice Ravel|1|mod
Claro de luna (Suite bergamasque)|Claude Debussy|2|mod
Gymnopédies|Erik Satie|3|mod
La consagración de la primavera|Ígor Stravinski|2|mod
El pájaro de fuego|Ígor Stravinski|3|mod
Pedro y el lobo|Serguéi Prokófiev|2|mod
Carmina Burana|Carl Orff|2|mod
Rhapsody in Blue|George Gershwin|2|mod
Los planetas|Gustav Holst|3|mod
Concierto de Aranjuez|Joaquín Rodrigo|2|mod
El amor brujo|Manuel de Falla|3|mod
Adiós Nonino|Astor Piazzolla|1|arg
Libertango|Astor Piazzolla|1|arg
Verano porteño|Astor Piazzolla|2|arg
Misa Criolla|Ariel Ramírez|2|arg
Alfonsina y el mar|Ariel Ramírez|2|arg
Estancia|Alberto Ginastera|3|arg
Malambo (Danzas argentinas)|Alberto Ginastera|3|arg
Se equivocó la paloma|Carlos Guastavino|3|arg
La cumparsita|Gerardo Matos Rodríguez|2|tango
Por una cabeza|Carlos Gardel|2|tango
Volver|Carlos Gardel|1|tango
Mi Buenos Aires querido|Carlos Gardel|2|tango
El día que me quieras|Carlos Gardel|2|tango
Cambalache|Enrique Santos Discépolo|2|tango
Uno|Mariano Mores|3|tango
El choclo|Ángel Villoldo|3|tango
La Puñalada|Pintín Castellanos|3|tango
Gracias a la vida|Violeta Parra|2|fol
Luna tucumana|Atahualpa Yupanqui|2|fol
Los ejes de mi carreta|Atahualpa Yupanqui|2|fol
Zamba de mi esperanza|Luis Profili|3|fol
Balderrama|Gustavo "Cuchi" Leguizamón|3|fol
Zamba para olvidar|Daniel Toro|3|fol
Sólo le pido a Dios|León Gieco|1|rock
Ojos de cielo|Víctor Heredia|3|rock
Mariposa tecknicolor|Fito Páez|2|rock
El amor después del amor|Fito Páez|2|rock
Rasguña las piedras|Charly García|2|rock
Los dinosaurios|Charly García|2|rock
Muchacha (ojos de papel)|Luis Alberto Spinetta|2|rock
Seguir viviendo sin tu amor|Luis Alberto Spinetta|2|rock
De música ligera|Gustavo Cerati|1|rock
Crimen|Gustavo Cerati|2|rock
Flaca|Andrés Calamaro|2|rock
@¿Qué cantante o banda hizo famosa la canción «{k}»?||2
Bohemian Rhapsody|Queen
We Will Rock You|Queen
Imagine|John Lennon
Hey Jude|The Beatles
Let It Be|The Beatles
Yesterday|The Beatles
(I Can't Get No) Satisfaction|The Rolling Stones
Thriller|Michael Jackson
Billie Jean|Michael Jackson
Like a Prayer|Madonna
Smells Like Teen Spirit|Nirvana
Hotel California|Eagles
Stairway to Heaven|Led Zeppelin
Another Brick in the Wall|Pink Floyd
Sweet Child O' Mine|Guns N' Roses
With or Without You|U2
Wonderwall|Oasis
Rolling in the Deep|Adele
Despacito|Luis Fonsi
La bamba|Ritchie Valens
Hips Don't Lie|Shakira
Livin' la vida loca|Ricky Martin
Matador|Los Fabulosos Cadillacs
Persiana americana|Soda Stereo
Mil horas|Los Abuelos de la Nada
Un vestido y un amor|Fito Páez
Tren al sur|Los Prisioneros
Lamento boliviano|Los Enanitos Verdes
Rezo por vos|Charly García y Luis Alberto Spinetta
Ji ji ji|Patricio Rey y sus Redonditos de Ricota
Spaghetti del rock|Divididos
El revelde|La Renga
Juguetes perdidos|Patricio Rey y sus Redonditos de Ricota
Arrancacorazones|Attaque 77
Costumbres argentinas|Los Abuelos de la Nada
La rubia tarada|Sumo
Ella usó mi cabeza como un revólver|Soda Stereo
Mi enfermedad|Los Fabulosos Cadillacs
Me voy|Julieta Venegas
Corazón espinado|Santana con Maná
Labios compartidos|Maná
@¿De qué instrumento se trata? Pista: {k}||2
Tiene 88 teclas blancas y negras|Piano
Instrumento de fuelle típico del tango|Bandoneón
Cuerdas, se toca con arco y se apoya en el hombro|Violín
Cuerdas, se toca con arco sentado y entre las piernas|Violonchelo
Viento metal con vara deslizante|Trombón
Viento metal con tres pistones y sonido brillante|Trompeta
Viento madera de una sola caña, usado en el jazz y es de metal|Saxofón
Viento madera de doble caña, de sonido nasal|Oboe
Flauta andina de caña con muescas|Quena
Pequeña guitarra andina de diez cuerdas|Charango
Tambor grande del folklore hecho con tronco ahuecado|Bombo legüero
Cuerdas pulsadas, 47 cuerdas en su versión de concierto|Arpa
Instrumento de viento de varios tubos atados, andino|Sikus
Cuatro cuerdas, pequeño, de origen hawaiano|Ukelele
Viento metal enorme y de sonido muy grave|Tuba
Placas de madera que se golpean con baquetas|Xilofón
Placas metálicas que se golpean, sonido dulce|Metalofón
Viento madera negro con una caña simple|Clarinete
Caja de madera que se toca sentado arriba de ella|Cajón peruano
Viento con lengüetas que se sopla y aspira, de bolsillo|Armónica
## cine
@¿Quién dirigió «{k}»?|¿Cuál de estas películas dirigió {v}?|2
Tiburón|Steven Spielberg|2|usa
E.T., el extraterrestre|Steven Spielberg|1|usa
Jurassic Park|Steven Spielberg|1|usa
La lista de Schindler|Steven Spielberg|2|usa
Titanic|James Cameron|1|usa
Avatar|James Cameron|1|usa
Terminator|James Cameron|2|usa
El padrino|Francis Ford Coppola|2|usa
Apocalypse Now|Francis Ford Coppola|3|usa
Taxi Driver|Martin Scorsese|2|usa
Buenos muchachos|Martin Scorsese|3|usa
El lobo de Wall Street|Martin Scorsese|2|usa
Pulp Fiction|Quentin Tarantino|2|usa
Kill Bill|Quentin Tarantino|2|usa
Bastardos sin gloria|Quentin Tarantino|3|usa
Origen|Christopher Nolan|2|usa
Interestelar|Christopher Nolan|2|usa
Oppenheimer|Christopher Nolan|2|usa
El caballero de la noche|Christopher Nolan|2|usa
Psicosis|Alfred Hitchcock|1|cla
Vértigo|Alfred Hitchcock|2|cla
Los pájaros|Alfred Hitchcock|2|cla
2001: Odisea del espacio|Stanley Kubrick|2|cla
El resplandor (película)|Stanley Kubrick|2|cla
La naranja mecánica|Stanley Kubrick|2|cla
El ciudadano|Orson Welles|2|cla
Tiempos modernos|Charles Chaplin|1|cla
El gran dictador|Charles Chaplin|2|cla
La guerra de las galaxias (1977)|George Lucas|1|usa
Volver al futuro|Robert Zemeckis|2|usa
Forrest Gump|Robert Zemeckis|2|usa
Gladiador|Ridley Scott|2|usa
Alien, el octavo pasajero|Ridley Scott|2|usa
Blade Runner|Ridley Scott|2|usa
El club de la pelea|David Fincher|2|usa
Pecados capitales (Seven)|David Fincher|3|usa
El señor de los anillos|Peter Jackson|1|usa
Sueños de libertad|Frank Darabont|3|usa
Parásitos|Bong Joon-ho|2|asia
El viaje de Chihiro|Hayao Miyazaki|2|asia
Mi vecino Totoro|Hayao Miyazaki|2|asia
Los siete samuráis|Akira Kurosawa|2|asia
Rashomon|Akira Kurosawa|3|asia
La dolce vita|Federico Fellini|2|eur
La vida es bella|Roberto Benigni|2|eur
Cinema Paradiso|Giuseppe Tornatore|3|eur
El séptimo sello|Ingmar Bergman|3|eur
Amélie|Jean-Pierre Jeunet|2|eur
Todo sobre mi madre|Pedro Almodóvar|2|eur
Hable con ella|Pedro Almodóvar|3|eur
Los otros|Alejandro Amenábar|3|eur
Mar adentro|Alejandro Amenábar|3|eur
El laberinto del fauno|Guillermo del Toro|2|lat
La forma del agua|Guillermo del Toro|2|lat
Roma|Alfonso Cuarón|2|lat
Gravedad|Alfonso Cuarón|2|lat
Birdman|Alejandro González Iñárritu|2|lat
El renacido|Alejandro González Iñárritu|2|lat
Amores perros|Alejandro González Iñárritu|2|lat
Ciudad de Dios|Fernando Meirelles|3|lat
El secreto de sus ojos|Juan José Campanella|1|arg
El hijo de la novia|Juan José Campanella|2|arg
Luna de Avellaneda|Juan José Campanella|2|arg
Relatos salvajes|Damián Szifron|1|arg
Nueve reinas|Fabián Bielinsky|2|arg
El aura|Fabián Bielinsky|3|arg
La historia oficial|Luis Puenzo|2|arg
Argentina, 1985|Santiago Mitre|2|arg
El clan|Pablo Trapero|2|arg
Leonera|Pablo Trapero|3|arg
La ciénaga|Lucrecia Martel|2|arg
Zama|Lucrecia Martel|3|arg
Camila|María Luisa Bemberg|2|arg
La Patagonia rebelde|Héctor Olivera|2|arg
No habrá más penas ni olvido|Héctor Olivera|3|arg
Esperando la carroza|Alejandro Doria|2|arg
Un lugar en el mundo|Adolfo Aristarain|2|arg
Martín (Hache)|Adolfo Aristarain|3|arg
Tango feroz|Marcelo Piñeyro|2|arg
Plata quemada (película)|Marcelo Piñeyro|3|arg
Kamchatka|Marcelo Piñeyro|3|arg
El ciudadano ilustre|Mariano Cohn y Gastón Duprat|2|arg
Medianeras|Gustavo Taretto|3|arg
Juan Moreira (1973)|Leonardo Favio|3|arg
La hora de los hornos|Fernando Solanas|3|arg
Esperando al mesías|Daniel Burman|3|arg
@¿En qué año se estrenó «{k}»?||3
El cantante de jazz, primera película sonora|1927
Lo que el viento se llevó|1939
Casablanca|1942
Psicosis|1960
2001: Odisea del espacio|1968
El padrino|1972
Tiburón|1975
La guerra de las galaxias|1977
E.T., el extraterrestre|1982
Volver al futuro|1985
Jurassic Park|1993
Titanic|1997
Matrix|1999
Avatar|2009
El secreto de sus ojos|2009
Relatos salvajes|2014
Argentina, 1985|2022
La historia oficial|1985
Toy Story, primera película hecha toda por computadora|1995
El rey león (animada)|1994
## geografia
@¿En qué país está la ciudad de {k}?|¿Cuál de estas ciudades está en {v}?|2
Toronto|Canadá|2|am
Montreal|Canadá|2|am
Vancouver|Canadá|2|am
Chicago|Estados Unidos|1|am
Los Ángeles|Estados Unidos|1|am
Miami|Estados Unidos|1|am
Guadalajara|México|2|am
Monterrey|México|2|am
Cancún|México|1|am
Medellín|Colombia|1|am
Cartagena de Indias|Colombia|2|am
Cali|Colombia|2|am
Guayaquil|Ecuador|2|am
Cusco|Perú|1|am
Arequipa|Perú|2|am
Santa Cruz de la Sierra|Bolivia|2|am
Cochabamba|Bolivia|2|am
Valparaíso|Chile|1|am
Viña del Mar|Chile|1|am
Punta Arenas|Chile|2|am
Antofagasta|Chile|2|am
Punta del Este|Uruguay|1|am
Colonia del Sacramento|Uruguay|2|am
Salto|Uruguay|3|am
Encarnación|Paraguay|2|am
Ciudad del Este|Paraguay|2|am
Río de Janeiro|Brasil|1|am
San Pablo|Brasil|1|am
Salvador de Bahía|Brasil|2|am
Florianópolis|Brasil|1|am
Porto Alegre|Brasil|2|am
Manaos|Brasil|2|am
Maracaibo|Venezuela|2|am
Barcelona|España|1|eu
Sevilla|España|1|eu
Valencia|España|1|eu
Bilbao|España|2|eu
Málaga|España|2|eu
Oporto|Portugal|2|eu
Marsella|Francia|2|eu
Lyon|Francia|2|eu
Niza|Francia|2|eu
Burdeos|Francia|2|eu
Milán|Italia|1|eu
Venecia|Italia|1|eu
Florencia|Italia|1|eu
Nápoles|Italia|1|eu
Turín|Italia|2|eu
Múnich|Alemania|1|eu
Hamburgo|Alemania|2|eu
Fráncfort|Alemania|2|eu
Colonia|Alemania|2|eu
Manchester|Reino Unido|1|eu
Liverpool|Reino Unido|1|eu
Edimburgo|Reino Unido|2|eu
Glasgow|Reino Unido|3|eu
Ámsterdam|Países Bajos|1|eu
Róterdam|Países Bajos|2|eu
Amberes|Bélgica|3|eu
Ginebra|Suiza|2|eu
Zúrich|Suiza|2|eu
Salzburgo|Austria|2|eu
Cracovia|Polonia|2|eu
San Petersburgo|Rusia|2|eu
Estambul|Turquía|1|eu
Tesalónica|Grecia|3|eu
Bombay|India|2|as
Calcuta|India|2|as
Shanghái|China|1|as
Hong Kong|China|1|as
Osaka|Japón|2|as
Kioto|Japón|2|as
Busan|Corea del Sur|2|as
Dubái|Emiratos Árabes Unidos|1|as
La Meca|Arabia Saudita|2|as
Jerusalén|Israel|2|as
Alejandría|Egipto|2|af
Casablanca|Marruecos|1|af
Marrakech|Marruecos|2|af
Ciudad del Cabo|Sudáfrica|1|af
Johannesburgo|Sudáfrica|2|af
Lagos|Nigeria|2|af
Zanzíbar|Tanzania|3|af
Sídney|Australia|1|oc
Melbourne|Australia|1|oc
Auckland|Nueva Zelanda|2|oc
@¿En qué país desemboca el río {k}?||3
Sena|Francia
Loira|Francia
Támesis|Reino Unido
Tíber|Italia
Po|Italia
Ebro|España
Guadalquivir|España
Tajo|Portugal
Volga|Rusia
Yangtsé|China
Río Amarillo|China
Mekong|Vietnam
Orinoco|Venezuela
Magdalena|Colombia
São Francisco|Brasil
Misisipi|Estados Unidos
San Lorenzo|Canadá
Zambeze|Mozambique
Níger|Nigeria
@¿En qué país está {k}?|¿Qué atractivo natural está en {v}?|2
El Gran Cañón del Colorado|Estados Unidos|1
El Salto Ángel|Venezuela|2
El monte Kilimanjaro|Tanzania|2
El monte Fuji|Japón|1
La Gran Barrera de Coral|Australia|1
Uluru o Ayers Rock|Australia|2
El salar de Uyuni|Bolivia|1
El desierto de Atacama|Chile|1
Las islas Galápagos|Ecuador|1
El lago Baikal|Rusia|2
Los fiordos de Geiranger|Noruega|3
La bahía de Ha Long|Vietnam|2
Los Alpes Dolomitas|Italia|3
La Capadocia|Turquía|2
Los cenotes de Yucatán|México|2
La isla de Pascua|Chile|1
Las Torres del Paine|Chile|2
Los Lençóis Maranhenses|Brasil|3
La selva Negra|Alemania|2
Los acantilados de Moher|Irlanda|3
El Serengueti|Tanzania|2
El delta del Okavango|Botsuana|3
@¿Cuál es el gentilicio de quien nace en {k}?||2
Brasil|brasileño
Costa Rica|costarricense
Estados Unidos|estadounidense
Bélgica|belga
Dinamarca|danés
Suecia|sueco
Finlandia|finlandés
Países Bajos|neerlandés
Grecia|griego
Marruecos|marroquí
Egipto|egipcio
India|indio
Israel|israelí
Irán|iraní
Afganistán|afgano
Nueva Zelanda|neozelandés
Puerto Rico|puertorriqueño
Honduras|hondureño
Nicaragua|nicaragüense
El Salvador|salvadoreño
Panamá|panameño
Guatemala|guatemalteco
Mónaco|monegasco
Chipre|chipriota
Madagascar|malgache
Croacia|croata
Vietnam|vietnamita
Tailandia|tailandés
Kenia|keniano
Mar del Plata|marplatense
Bahía Blanca|bahiense
Santiago del Estero|santiagueño
Rosario|rosarino
Mendoza|mendocino
Neuquén|neuquino
Salta|salteño
Tucumán|tucumano
Jujuy|jujeño
Corrientes|correntino
Entre Ríos|entrerriano
La Plata|platense
Córdoba (Argentina)|cordobés
Buenos Aires (ciudad)|porteño
Tierra del Fuego|fueguino
Santa Fe|santafesino
Chaco|chaqueño
Misiones|misionero
Catamarca|catamarqueño
San Luis|puntano
San Juan|sanjuanino
La Rioja (Argentina)|riojano
Formosa|formoseño
La Pampa|pampeano
Río Negro|rionegrino
Chubut|chubutense
Santa Cruz (Argentina)|santacruceño
## historia
@¿En qué año ocurrió: {k}?||2
La llegada de Colón a América|1492|1
La Revolución de Mayo|1810|1
La declaración de la independencia argentina|1816|1
El cruce de los Andes de San Martín|1817|2
La Revolución francesa (toma de la Bastilla)|1789|2
La independencia de Estados Unidos|1776|2
La caída del Muro de Berlín|1989|2
El inicio de la Primera Guerra Mundial|1914|2
El inicio de la Segunda Guerra Mundial|1939|2
El fin de la Segunda Guerra Mundial|1945|2
La llegada del hombre a la Luna|1969|1
La guerra de Malvinas|1982|1
La vuelta de la democracia a la Argentina|1983|1
La sanción de la Constitución argentina|1853|2
La caída de Constantinopla|1453|3
La caída del Imperio romano de Occidente|476|3
La batalla de Waterloo|1815|3
La Revolución rusa|1917|2
La disolución de la Unión Soviética|1991|2
Los atentados a las Torres Gemelas|2001|1
El hundimiento del Titanic|1912|2
El descubrimiento de la penicilina|1928|3
La batalla de Caseros|1852|3
La fundación de Buenos Aires por Juan de Garay|1580|3
La primera fundación de Buenos Aires por Pedro de Mendoza|1536|3
La creación del Virreinato del Río de la Plata|1776|3
Las invasiones inglesas a Buenos Aires (primera)|1806|3
El primer voto femenino en elecciones nacionales argentinas|1951|3
La sanción de la Ley Sáenz Peña|1912|3
La Reforma Universitaria de Córdoba|1918|3
La creación de la bandera por Belgrano|1812|2
La batalla de Tucumán|1812|3
La batalla de Salta|1813|3
La Asamblea del Año XIII|1813|2
La batalla de Maipú|1818|3
La batalla de Ayacucho|1824|3
La conquista de Tenochtitlan por Cortés|1521|3
La primera vuelta al mundo (regreso de Elcano)|1522|3
La Reforma protestante de Lutero|1517|3
La coronación de Carlomagno|800|3
La batalla de Hastings|1066|3
La Revolución cubana|1959|2
La crisis de los misiles en Cuba|1962|3
El golpe de Estado de 1976 en Argentina|1976|2
El Cordobazo|1969|3
El primer viaje de Yuri Gagarin al espacio|1961|2
La creación de la ONU|1945|3
El atentado a la AMIA|1994|2
La reforma de la Constitución argentina|1994|2
La crisis argentina del "corralito"|2001|2
@¿Quién fue {k}?||2
Cleopatra|Última reina del Egipto ptolemaico
Julio César|General y dictador romano
Alejandro Magno|Rey de Macedonia que conquistó un gran imperio
Carlomagno|Rey de los francos y emperador en el año 800
Gengis Kan|Fundador del Imperio mongol
Juana de Arco|Heroína francesa de la Guerra de los Cien Años
Marco Polo|Viajero veneciano que llegó a China
Hernán Cortés|Conquistador del Imperio azteca
Francisco Pizarro|Conquistador del Imperio inca
Fernando de Magallanes|Navegante que inició la primera vuelta al mundo
Isabel I de Inglaterra|Reina inglesa que venció a la Armada Invencible
Napoleón Bonaparte|Emperador de los franceses
Simón Bolívar|Libertador de Venezuela, Colombia, Ecuador, Perú y Bolivia
José de San Martín|Libertador de Argentina, Chile y Perú
Manuel Belgrano|Creador de la bandera argentina
Mariano Moreno|Secretario de la Primera Junta
Cornelio Saavedra|Presidente de la Primera Junta
Juan Manuel de Rosas|Gobernador de Buenos Aires y caudillo federal
Justo José de Urquiza|Vencedor en Caseros y primer presidente constitucional
Domingo Faustino Sarmiento|Presidente y gran impulsor de la educación
Abraham Lincoln|Presidente de EE. UU. que abolió la esclavitud
Winston Churchill|Primer ministro británico en la Segunda Guerra
Mahatma Gandhi|Líder de la independencia de la India
Nelson Mandela|Primer presidente negro de Sudáfrica
Martin Luther King|Líder por los derechos civiles en EE. UU.
Eva Perón|Primera dama y líder política argentina
Hipólito Yrigoyen|Primer presidente argentino elegido con voto secreto
Raúl Alfonsín|Presidente del regreso de la democracia en 1983
Martín Miguel de Güemes|Caudillo salteño que defendió la frontera norte
Juana Azurduy|Heroína altoperuana de la independencia
Tupac Amaru II|Líder de una gran rebelión indígena en Perú en 1780
Lautaro|Líder mapuche que enfrentó a los españoles
Atahualpa|Último emperador inca
Moctezuma II|Emperador azteca al llegar Cortés
## ciencia
@¿Qué científico se asocia con {k}?|¿Por qué es famoso {v}?|2
La teoría de la relatividad|Albert Einstein|1
Las leyes del movimiento y la gravitación universal|Isaac Newton|1
La teoría de la evolución por selección natural|Charles Darwin|1
Las leyes de la herencia con arvejas|Gregor Mendel|2
El descubrimiento de la penicilina|Alexander Fleming|2
La pasteurización y la vacuna antirrábica|Louis Pasteur|2
El descubrimiento del radio y el polonio|Marie Curie|2
La tabla periódica de los elementos|Dmitri Mendeléyev|2
El modelo heliocéntrico|Nicolás Copérnico|2
Las leyes de las órbitas elípticas de los planetas|Johannes Kepler|3
El descubrimiento del electrón|J. J. Thomson|3
El modelo atómico con núcleo|Ernest Rutherford|3
El modelo atómico con niveles de energía|Niels Bohr|3
El principio de incertidumbre|Werner Heisenberg|3
La ecuación de onda de la mecánica cuántica|Erwin Schrödinger|3
La constante y la teoría cuántica de la radiación|Max Planck|3
El descubrimiento de los rayos X|Wilhelm Röntgen|2
El descubrimiento de la radiactividad|Henri Becquerel|3
Las leyes del electromagnetismo|James Clerk Maxwell|3
La inducción electromagnética|Michael Faraday|3
El principio de flotación|Arquímedes|1
La ley de conservación de la masa|Antoine Lavoisier|3
El bacilo de la tuberculosis|Robert Koch|3
La primera vacuna, contra la viruela|Edward Jenner|2
La estructura de doble hélice del ADN|Watson y Crick|2
La deriva continental|Alfred Wegener|3
La expansión del universo|Edwin Hubble|3
La radiación de los agujeros negros|Stephen Hawking|2
La ley de la palanca y el tornillo para elevar agua|Arquímedes|2
El método científico experimental con péndulos y planos inclinados|Galileo Galilei|2
La clasificación de los seres vivos con nombre en latín|Carl Linneo|3
La teoría celular de los animales|Theodor Schwann|3
La ley de los gases a temperatura constante|Robert Boyle|3
La fisión nuclear|Lise Meitner y Otto Hahn|3
El primer reactor nuclear|Enrico Fermi|3
La hormona de la hipófisis y el azúcar (Nobel 1947)|Bernardo Houssay|3
Los azúcares nucleótidos (Nobel 1970)|Luis Federico Leloir|3
Los anticuerpos monoclonales (Nobel 1984)|César Milstein|3
La identificación por huellas dactilares|Juan Vucetich|2
Los fósiles de la pampa y la paleontología argentina|Florentino Ameghino|3
El by-pass coronario|René Favaloro|2
@¿Qué mide {k}?||2
El termómetro|La temperatura
El barómetro|La presión atmosférica
El anemómetro|La velocidad del viento
El higrómetro|La humedad del aire
El pluviómetro|La lluvia caída
El sismógrafo|Los movimientos sísmicos
El odómetro|La distancia recorrida
El voltímetro|La diferencia de potencial eléctrico
El amperímetro|La intensidad de corriente
El dinamómetro|La fuerza
El cronómetro|El tiempo
El densímetro|La densidad de un líquido
El fotómetro|La intensidad de la luz
El tensiómetro|La presión arterial
El decibelímetro|El nivel de sonido
El altímetro|La altura
El taquímetro|Ángulos y distancias en topografía
@¿Qué magnitud se mide en {k}?|¿En qué unidad se mide {v}?|2
Newtons|Fuerza
Julios|Energía
Vatios|Potencia
Pascales|Presión
Voltios|Tensión eléctrica
Amperios|Corriente eléctrica
Ohmios|Resistencia eléctrica
Hercios|Frecuencia
Kelvin|Temperatura absoluta
Candelas|Intensidad luminosa
Moles|Cantidad de sustancia
Decibeles|Intensidad del sonido
Años luz|Distancias astronómicas
Calorías|Energía de los alimentos
Nudos|Velocidad de barcos y aviones
Quilates|Pureza del oro o peso de gemas
Culombios|Carga eléctrica
Teslas|Campo magnético
Lúmenes|Flujo luminoso
@¿Qué estudia la {k}?|¿Cómo se llama la ciencia que estudia {v}?|2
Botánica|Las plantas
Zoología|Los animales
Entomología|Los insectos
Ornitología|Las aves
Ictiología|Los peces
Herpetología|Los reptiles y anfibios
Micología|Los hongos
Microbiología|Los microorganismos
Genética|La herencia biológica
Ecología|La relación de los seres vivos con su ambiente
Geología|La composición y estructura de la Tierra
Sismología|Los terremotos
Vulcanología|Los volcanes
Meteorología|El tiempo atmosférico
Climatología|El clima a largo plazo
Oceanografía|Los océanos
Paleontología|Los fósiles
Arqueología|Las culturas antiguas por sus restos
Antropología|El ser humano y sus culturas
Astronomía|Los astros
Cosmología|El origen y la evolución del universo
Etimología|El origen de las palabras
Cartografía|La elaboración de mapas
Hidrología|Las aguas
Edafología|Los suelos
Citología|Las células
Histología|Los tejidos
Virología|Los virus
Toxicología|Los venenos
Psicología|La mente y el comportamiento
Sociología|La sociedad
Demografía|La población
Numismática|Las monedas
Filatelia (como afición)|Los sellos postales
Heráldica|Los escudos de armas
Caligrafía|La escritura bella
## inventos
@¿Quién inventó {k}?|¿Qué inventó {v}?|2
El teléfono|Alexander Graham Bell|1
La lámpara incandescente práctica|Thomas Edison|1
El fonógrafo|Thomas Edison|2
La radio (telegrafía sin hilos)|Guglielmo Marconi|2
La corriente alterna|Nikola Tesla|2
La pila eléctrica|Alessandro Volta|2
La dinamita|Alfred Nobel|2
La imprenta de tipos móviles|Johannes Gutenberg|1
El avión|Hermanos Wright|1
El automóvil a nafta|Karl Benz|2
El motor diésel|Rudolf Diesel|2
La máquina de vapor mejorada|James Watt|2
El telégrafo y su código|Samuel Morse|2
El cinematógrafo|Hermanos Lumière|2
El pararrayos|Benjamin Franklin|2
La vacuna contra la viruela|Edward Jenner|2
El bolígrafo|Ladislao Biro|1
La dactiloscopia (huellas)|Juan Vucetich|2
La transfusión con sangre citratada|Luis Agote|3
El stent balón-expandible|Julio Palmaz|3
El corazón artificial (implantado en 1969)|Domingo Liotta|3
El sistema Braille|Louis Braille|2
El globo aerostático|Hermanos Montgolfier|2
El submarino eléctrico Peral|Isaac Peral|3
El autogiro|Juan de la Cierva|3
La World Wide Web|Tim Berners-Lee|2
El primer celular de mano|Martin Cooper|3
El horno de microondas|Percy Spencer|3
El aire acondicionado moderno|Willis Carrier|3
El marcapasos implantable|Wilson Greatbatch|3
El velcro|George de Mestral|3
La calculadora mecánica Pascalina|Blaise Pascal|3
El reloj de péndulo|Christiaan Huygens|3
El barómetro|Evangelista Torricelli|3
El termómetro de mercurio|Daniel Fahrenheit|3
El estetoscopio|René Laennec|3
La televisión mecánica|John Logie Baird|3
El motor a reacción|Frank Whittle|3
La máquina analítica|Charles Babbage|3
El código QR|Masahiro Hara|3
El láser|Theodore Maiman|3
La radio de transistores (el transistor)|Bardeen, Brattain y Shockley|3
El ascensor seguro|Elisha Otis|3
Los jeans con remaches|Levi Strauss y Jacob Davis|2
El cierre relámpago|Whitcomb Judson|3
La lavadora eléctrica|Alva Fisher|3
La máquina de coser práctica|Isaac Singer|3
El neumático con cámara de aire|John Boyd Dunlop|3
La fotografía|Joseph Niépce|3
El pasteurizado|Louis Pasteur|2
## cuerpo
@¿En qué parte del cuerpo está {k}?||2
El fémur|En el muslo
La tibia|En la pierna
El húmero|En el brazo
El cúbito|En el antebrazo
La clavícula|En el hombro
El omóplato|En la espalda, a la altura del hombro
La rótula|En la rodilla
El esternón|En el centro del pecho
El coxis|Al final de la columna
El calcáneo|En el talón
El atlas|En el cuello, primera vértebra
El estribo|En el oído medio
La mandíbula|En la cara, abajo
Las falanges|En los dedos
El metatarso|En el pie
El carpo|En la muñeca
El páncreas|Detrás del estómago
El apéndice|En el comienzo del intestino grueso
La tiroides|En el cuello
La hipófisis|En la base del cerebro
El diafragma|Debajo de los pulmones
La vesícula biliar|Debajo del hígado
El bíceps|En el brazo, adelante
El tríceps|En el brazo, atrás
Los gemelos|En la pantorrilla
El cuádriceps|En el muslo, adelante
El trapecio|En la espalda alta y el cuello
Los aductores|En la cara interna del muslo
El glúteo mayor|En la cola
La córnea|En el ojo
El tímpano|En el oído
La epiglotis|En la garganta
Las amígdalas|En la garganta
Los alvéolos|En los pulmones
Las nefronas|En los riñones
@¿A qué sistema o aparato pertenece {k}?||2
El estómago|Aparato digestivo
El esófago|Aparato digestivo
El intestino delgado|Aparato digestivo
El hígado|Aparato digestivo
La tráquea|Aparato respiratorio
Los bronquios|Aparato respiratorio
Los pulmones|Aparato respiratorio
El corazón|Aparato circulatorio
Las arterias|Aparato circulatorio
Las venas|Aparato circulatorio
Los riñones|Aparato urinario
La vejiga|Aparato urinario
Los uréteres|Aparato urinario
El cerebro|Sistema nervioso
La médula espinal|Sistema nervioso
Los nervios|Sistema nervioso
La tiroides|Sistema endocrino
La hipófisis|Sistema endocrino
Las glándulas suprarrenales|Sistema endocrino
El bazo|Sistema linfático e inmune
Los ganglios linfáticos|Sistema linfático e inmune
Los huesos|Sistema óseo
Los músculos|Sistema muscular
La piel|Sistema tegumentario
@¿Qué función cumple {k}?||3
La insulina|Bajar el azúcar en sangre
La adrenalina|Preparar el cuerpo ante el peligro
La melatonina|Regular el sueño
La hemoglobina|Transportar oxígeno
Los glóbulos blancos|Defender de infecciones
Las plaquetas|Coagular la sangre
La bilis|Ayudar a digerir grasas
La saliva|Empezar la digestión y humedecer la comida
La mielina|Acelerar los impulsos nerviosos
El cerebelo|Coordinar el equilibrio y los movimientos
El hipocampo|Formar recuerdos
Los riñones|Filtrar la sangre
La tiroides|Regular el metabolismo
El diafragma|Permitir la respiración
Las válvulas cardíacas|Impedir que la sangre vuelva atrás
La retina|Captar la luz
El tímpano|Vibrar con el sonido
Los cilios de la tráquea|Barrer polvo y mucosidad
La vesícula biliar|Almacenar la bilis
El colágeno|Dar firmeza a piel, tendones y huesos
@¿Qué médico se ocupa de {k}?|¿De qué se ocupa un {v}?|2
El corazón|Cardiólogo
La piel|Dermatólogo
Los ojos|Oftalmólogo
Los niños|Pediatra
Los dientes|Odontólogo
Los huesos y articulaciones|Traumatólogo
Los riñones|Nefrólogo
El sistema nervioso|Neurólogo
Las hormonas y glándulas|Endocrinólogo
El oído, la nariz y la garganta|Otorrinolaringólogo
El aparato digestivo|Gastroenterólogo
Los pulmones|Neumonólogo
La salud de la mujer y el embarazo|Ginecólogo
Los adultos mayores|Geriatra
El cáncer|Oncólogo
La sangre|Hematólogo
Las vías urinarias|Urólogo
La mente y las emociones|Psiquiatra
Las alergias|Alergista
Los pies|Podólogo
## animales
@¿Cómo se llama la cría de {k}?|¿De qué animal es la cría llamada «{v}»?|2
el caballo|potrillo
el burro|pollino
la vaca|ternero
la oveja|cordero
la cabra|cabrito
el cerdo|lechón
el perro|cachorro
el gato|gatito
el conejo|gazapo
el pato|patito
la gallina|pollito
el león|cachorro de león
el ciervo|cervato
la ballena|ballenato
el águila|aguilucho
la paloma|pichón
el lobo|lobezno
el oso|osezno
el jabalí|jabato
la liebre|lebrato
la rana|renacuajo
la mariposa|oruga
@¿Cómo se llama el grupo de {k}?||2
lobos|Manada
peces|Cardumen
abejas|Enjambre
pájaros|Bandada
ovejas|Rebaño
cerdos|Piara
perros de caza|Jauría
vacas|Vacada
caballos|Caballada
leones|Manada
hormigas|Colonia
mulas|Recua
gansos|Parvada
ciervos|Manada
langostas|Plaga
@¿Qué tipo de animal es {k}?||2
el delfín|Mamífero
la ballena|Mamífero
el murciélago|Mamífero
el ornitorrinco|Mamífero
la foca|Mamífero
el tiburón|Pez
el caballito de mar|Pez
la anguila|Pez
la raya|Pez
el pingüino|Ave
el avestruz|Ave
el kiwi|Ave
el ñandú|Ave
la salamandra|Anfibio
el sapo|Anfibio
el ajolote|Anfibio
la tortuga|Reptil
el cocodrilo|Reptil
la iguana|Reptil
el yacaré|Reptil
la víbora de la cruz|Reptil
la araña|Arácnido
el escorpión|Arácnido
la garrapata|Arácnido
el cangrejo|Crustáceo
la langosta de mar|Crustáceo
el camarón|Crustáceo
el pulpo|Molusco
el caracol|Molusco
el calamar|Molusco
la medusa|Cnidario
la estrella de mar|Equinodermo
la lombriz de tierra|Anélido
la mariposa|Insecto
el escarabajo|Insecto
@¿Dónde vive naturalmente {k}?||2
el canguro|Australia
el koala|Australia
el ornitorrinco|Australia
el kiwi|Nueva Zelanda
el panda gigante|China
el tigre de Bengala|India
el orangután|Borneo y Sumatra
el lémur|Madagascar
la jirafa|África
el hipopótamo|África
la cebra|África
el oso polar|El Ártico
el pingüino emperador|La Antártida
el yaguareté|Sudamérica y Centroamérica
el guanaco|Sudamérica
el bisonte americano|Norteamérica
el dromedario|Norte de África y Medio Oriente
el camello bactriano|Asia central
el dragón de Komodo|Indonesia
@¿Qué come principalmente {k}?||2
el oso panda|Bambú
el koala|Hojas de eucalipto
el oso hormiguero|Hormigas y termitas
la ballena azul|Kril
el colibrí|Néctar
el buitre|Carroña
la jirafa|Hojas de acacia
el gusano de seda|Hojas de morera
el mosquito hembra|Sangre
la vaca|Pasto
el flamenco|Pequeños crustáceos y algas
el castor|Corteza y ramas
## espacio
@¿Qué planeta tiene la luna {k}?|¿Cuál de estas es una luna de {v}?|3
Fobos|Marte
Deimos|Marte
Ío|Júpiter
Europa|Júpiter
Ganímedes|Júpiter
Calisto|Júpiter
Titán|Saturno
Encélado|Saturno
Mimas|Saturno
Rea|Saturno
Titania|Urano
Oberón|Urano
Miranda|Urano
Tritón|Neptuno
Caronte|Plutón
@¿Cuál es el planeta número {k} desde el Sol?|¿Qué lugar ocupa {v} desde el Sol?|2
1|Mercurio
2|Venus
3|Tierra
4|Marte
5|Júpiter
6|Saturno
7|Urano
8|Neptuno
@¿En qué constelación está la estrella {k}?||3
Betelgeuse|Orión
Rigel|Orión
Sirio|Can Mayor
Aldebarán|Tauro
Antares|Escorpio
Vega|Lira
Altair|Águila
Deneb|Cisne
Polaris (estrella polar)|Osa Menor
Arturo|Boyero
Canopus|Carina (Quilla)
Espiga|Virgo
Régulo|Leo
Acrux|Cruz del Sur
@¿Qué hizo la misión o nave {k}?||3
Sputnik 1|Fue el primer satélite artificial (1957)
Vostok 1|Llevó a Gagarin, el primer humano en órbita
Apolo 11|Llevó a los primeros humanos a la Luna
Apolo 13|Volvió a salvo tras una explosión
Voyager 1|Es la sonda que llegó más lejos, al espacio interestelar
Hubble|Telescopio espacial en órbita desde 1990
James Webb|Telescopio infrarrojo lanzado en 2021
Curiosity|Rover que explora Marte desde 2012
Perseverance|Rover de Marte que llevó un helicóptero
New Horizons|Fotografió Plutón de cerca en 2015
Cassini|Estudió Saturno y sus anillos hasta 2017
Rosetta|Se posó con un módulo sobre un cometa
Juno|Estudia Júpiter desde 2016
Luna 9|Primer aterrizaje suave en la Luna (1966)
Chang'e 4|Primera llegada a la cara oculta de la Luna
SAOCOM 1A|Satélite argentino de radar para el agro
ARSAT-1|Primer satélite geoestacionario argentino
## comida
@¿De qué país es típico el plato {k}?|¿Cuál de estos platos es típico de {v}?|2
Paella|España|1|eu
Gazpacho|España|2|eu
Tortilla de papas|España|1|eu
Fabada asturiana|España|3|eu
Pizza napolitana|Italia|1|eu
Risotto|Italia|2|eu
Lasaña|Italia|1|eu
Ossobuco|Italia|3|eu
Tiramisú|Italia|2|eu
Croissant|Francia|1|eu
Ratatouille|Francia|2|eu
Crème brûlée|Francia|2|eu
Quiche lorraine|Francia|3|eu
Fondue|Suiza|2|eu
Strudel de manzana|Austria|2|eu
Goulash|Hungría|2|eu
Moussaka|Grecia|2|eu
Souvlaki|Grecia|3|eu
Bacalhau à Brás|Portugal|3|eu
Pastel de nata|Portugal|2|eu
Fish and chips|Reino Unido|1|eu
Salchicha con chucrut|Alemania|2|eu
Pierogi|Polonia|3|eu
Borscht|Ucrania|3|eu
Smørrebrød|Dinamarca|3|eu
Sushi|Japón|1|as
Ramen|Japón|1|as
Tempura|Japón|2|as
Kimchi|Corea del Sur|2|as
Bibimbap|Corea del Sur|3|as
Pato laqueado|China|2|as
Dim sum|China|2|as
Pad thai|Tailandia|2|as
Pho|Vietnam|2|as
Curry de pollo tikka masala|India|2|as
Biryani|India|3|as
Kebab|Turquía|2|as
Baklava|Turquía|2|as
Cuscús|Marruecos|2|af
Tajín|Marruecos|3|af
Tacos|México|1|am
Mole poblano|México|2|am
Chiles en nogada|México|3|am
Ceviche|Perú|1|am
Lomo saltado|Perú|2|am
Ají de gallina|Perú|3|am
Feijoada|Brasil|1|am
Pão de queijo|Brasil|2|am
Arepas|Venezuela|1|am
Pabellón criollo|Venezuela|3|am
Bandeja paisa|Colombia|2|am
Ajiaco|Colombia|3|am
Pastel de choclo|Chile|2|am
Curanto|Chile|3|am
Chivito|Uruguay|2|am
Sopa paraguaya|Paraguay|2|am
Chipá|Paraguay|2|am
Salteñas|Bolivia|2|am
Hamburguesa|Estados Unidos|1|am
Hot dog|Estados Unidos|1|am
Poutine|Canadá|3|am
Locro|Argentina|1|am
Matambre a la pizza|Argentina|2|am
@¿Qué ingrediente principal tiene {k}?||2
el guacamole|Palta
el hummus|Garbanzos
la polenta|Harina de maíz
la humita|Choclo
el gazpacho|Tomate
el pesto|Albahaca
la mayonesa|Huevo y aceite
el tofu|Soja
el sushi|Arroz
el dulce de membrillo|Membrillo
el chipá|Almidón de mandioca y queso
la tapioca|Mandioca
el mazapán|Almendras
la sidra|Manzana
el sake|Arroz
la cerveza|Cebada
el tequila|Agave
el ron|Caña de azúcar
la chicha andina|Maíz
el vodka (tradicional)|Cereales o papa
el baba ganoush|Berenjena
el tzatziki|Yogur y pepino
el chucrut|Repollo
el dulce de batata|Batata
la mazamorra|Maíz blanco
la natilla|Leche y huevo
@¿Qué es {k}?||3
el azafrán|Los estigmas secos de una flor
la canela|La corteza de un árbol
la pimienta negra|El fruto seco de una enredadera
el clavo de olor|El capullo seco de una flor
la vainilla|El fruto de una orquídea
el jengibre|Un tallo subterráneo (rizoma)
la nuez moscada|La semilla de un árbol
el pimentón|Ají seco y molido
el comino|Semillas de una planta parecida al perejil
el orégano|Hojas secas de una hierba
la cúrcuma|Un rizoma que da color amarillo
el wasabi|Una raíz picante japonesa
## deportes
@¿En qué deporte se destacó {k}?|¿Cuál de estos deportistas se destacó en {v}?|2
Lionel Messi|Fútbol|1
Diego Maradona|Fútbol|1
Pelé|Fútbol|1
Emanuel Ginóbili|Básquet|1
Luis Scola|Básquet|2
Michael Jordan|Básquet|1
LeBron James|Básquet|2
Gabriela Sabatini|Tenis|1
Guillermo Vilas|Tenis|1
Juan Martín del Potro|Tenis|1
Roger Federer|Tenis|1
Rafael Nadal|Tenis|1
Serena Williams|Tenis|2
Juan Manuel Fangio|Automovilismo|1
Carlos Reutemann|Automovilismo|2
Ayrton Senna|Automovilismo|1
Lewis Hamilton|Automovilismo|2
Carlos Monzón|Boxeo|1
Muhammad Ali|Boxeo|1
Nicolino Locche|Boxeo|2
Sergio "Maravilla" Martínez|Boxeo|2
Luciana Aymar|Hockey sobre césped|1
Hugo Porta|Rugby|2
Agustín Pichot|Rugby|2
Paula Pareto|Judo|1
Usain Bolt|Atletismo|1
Jeannette Campbell|Natación|3
Michael Phelps|Natación|1
Georgina Bardach|Natación|3
Delfina Pignatiello|Natación|2
Santiago Lange|Vela|2
Carlos Espínola|Windsurf|3
Adolfo Cambiaso|Polo|2
Ángel Cabrera|Golf|2
Roberto De Vicenzo|Golf|2
Tiger Woods|Golf|1
Nadia Comaneci|Gimnasia artística|2
Simone Biles|Gimnasia artística|2
Juan Curuchet|Ciclismo|2
Lance Armstrong|Ciclismo|2
Valentino Rossi|Motociclismo|2
Marc Márquez|Motociclismo|2
Kevin Benavides|Rally (Dakar en motos)|2
Germán Chiaraviglio|Salto con garrocha|3
Braian Toledo|Lanzamiento de jabalina|3
Facundo Campazzo|Básquet|2
Los Pumas|Rugby|1
Las Leonas|Hockey sobre césped|1
@¿Cuántos jugadores por equipo hay en cancha en {k}?||2
Fútbol|11
Básquet|5
Vóley|6
Rugby (union)|15
Rugby seven|7
Hockey sobre césped|11
Hockey sobre hielo|6
Hándbol|7
Waterpolo|7
Fútbol de salón (futsal)|5
Béisbol|9
Polo|4
Pato|4
@¿En qué ciudad se hicieron los Juegos Olímpicos de verano de {k}?|¿En qué año fueron los Juegos Olímpicos de {v}?|2
1896|Atenas|3
1936|Berlín|3
1968|México|3
1972|Múnich|3
1976|Montreal|3
1980|Moscú|3
1984|Los Ángeles|3
1988|Seúl|3
1992|Barcelona|2
1996|Atlanta|2
2000|Sídney|2
2008|Pekín|2
2012|Londres|2
2016|Río de Janeiro|1
2021 (de 2020)|Tokio|2
2024|París|1
@¿En qué país se jugó el Mundial de fútbol de {k}?|¿En qué año fue el Mundial de {v}?|2
1930|Uruguay|3
1950|Brasil (el del Maracanazo)|3
1958|Suecia|3
1962|Chile|3
1966|Inglaterra|3
1970|México|2
1974|Alemania Federal|3
1978|Argentina|1
1982|España|2
1990|Italia|2
1994|Estados Unidos|2
1998|Francia|2
2002|Corea del Sur y Japón|2
2006|Alemania|2
2010|Sudáfrica|2
2014|Brasil|1
2018|Rusia|1
2022|Catar|1
@¿Qué selección ganó el Mundial de {k}?||2
1930|Uruguay|3
1950|Uruguay|3
1958|Brasil|3
1966|Inglaterra|2
1970|Brasil|2
1974|Alemania Federal|3
1978|Argentina|1
1982|Italia|2
1986|Argentina|1
1990|Alemania Federal|2
1994|Brasil|2
1998|Francia|2
2002|Brasil|2
2006|Italia|2
2010|España|2
2014|Alemania|1
2018|Francia|1
2022|Argentina|1
## tecnologia
@¿Qué significa la sigla {k}?||2
CPU|Unidad central de procesamiento
RAM|Memoria de acceso aleatorio
ROM|Memoria de solo lectura
GPU|Unidad de procesamiento gráfico
SSD|Unidad de estado sólido
USB|Bus serie universal
HTML|Lenguaje de marcado de hipertexto
HTTP|Protocolo de transferencia de hipertexto
URL|Localizador uniforme de recursos
PDF|Formato de documento portátil
GPS|Sistema de posicionamiento global
LAN|Red de área local
VPN|Red privada virtual
IP|Protocolo de internet
DNS|Sistema de nombres de dominio
IA|Inteligencia artificial
LED|Diodo emisor de luz
LCD|Pantalla de cristal líquido
NFC|Comunicación de campo cercano
QR|Respuesta rápida
SMS|Servicio de mensajes cortos
OS|Sistema operativo
BIOS|Sistema básico de entrada y salida
@¿Qué empresa creó {k}?|¿Cuál de estos productos creó {v}?|2
Windows|Microsoft|1
Word y Excel|Microsoft|1
Xbox|Microsoft|2
Android|Google|1
Chrome|Google|1
YouTube (la compró en 2006)|Google|2
iPhone|Apple|1
macOS|Apple|2
PlayStation|Sony|1
Walkman|Sony|2
Game Boy|Nintendo|2
Mario Bros.|Nintendo|1
Galaxy|Samsung|1
Instagram (la compró en 2012)|Facebook (Meta)|2
WhatsApp (la compró en 2014)|Facebook (Meta)|2
Kindle|Amazon|2
Alexa|Amazon|2
ChatGPT|OpenAI|1
Claude|Anthropic|2
Photoshop|Adobe|2
Acrobat y PDF|Adobe|3
Minecraft|Mojang|2
Fortnite|Epic Games|2
Mercado Pago|Mercado Libre|1
Java (lenguaje)|Sun Microsystems|3
@¿Qué extensión suele tener un archivo de {k}?||2
imagen fotográfica comprimida|.jpg
imagen con transparencia|.png
animación corta en bucle|.gif
música comprimida|.mp3
video común|.mp4
documento de Word|.docx
planilla de Excel|.xlsx
presentación de PowerPoint|.pptx
documento portátil para imprimir|.pdf
texto plano|.txt
archivo comprimido|.zip
programa de Windows|.exe
página web|.html
instalador de Android|.apk
hoja de estilos web|.css
## mitologia
@¿Cómo se llama en Roma el dios griego {k}?|¿Cuál es el nombre griego del dios romano {v}?|2
Zeus|Júpiter
Hera|Juno
Poseidón|Neptuno
Hades|Plutón
Ares|Marte
Afrodita|Venus
Atenea|Minerva
Artemisa|Diana
Hermes|Mercurio
Hefesto|Vulcano
Dionisio|Baco
Deméter|Ceres
Hestia|Vesta
Cronos|Saturno
Eros|Cupido
Perséfone|Proserpina
Gea|Terra
Helios|Sol
Selene|Luna
Eos|Aurora
@¿De qué era dios o diosa {k}?||2
Zeus|El cielo y el rayo
Poseidón|El mar
Hades|El inframundo
Ares|La guerra
Afrodita|El amor y la belleza
Atenea|La sabiduría
Apolo|La luz, la música y la poesía
Artemisa|La caza
Hermes|Los mensajeros y viajeros
Hefesto|La fragua y el fuego
Dionisio|El vino y la fiesta
Deméter|La agricultura
Hestia|El hogar
Eolo|Los vientos
Nike|La victoria
Hipnos|El sueño
Tánatos|La muerte
Némesis|La venganza
Tyche|La fortuna
Pan|Los pastores y la naturaleza
Ra|El sol (Egipto)
Anubis|Los muertos y el embalsamamiento (Egipto)
Thot|La escritura y la sabiduría (Egipto)
Osiris|El más allá (Egipto)
Thor|El trueno (nórdico)
Odín|La sabiduría y la guerra (nórdico)
Freyja|El amor y la fertilidad (nórdico)
Inti|El sol (inca)
Pachamama|La tierra (andina)
Tláloc|La lluvia (azteca)
@¿Qué criatura de la mitología es {k}?||2
Mitad hombre y mitad caballo|Centauro
Mitad hombre y mitad toro|Minotauro
Caballo alado|Pegaso
Gigante de un solo ojo|Cíclope
Ave que renace de sus cenizas|Fénix
León con cabeza humana (Egipto)|Esfinge
Cuerpo de león con cabeza y alas de águila|Grifo
Serpiente de muchas cabezas|Hidra
Perro de tres cabezas|Cerbero
Mujer con serpientes en vez de pelo|Medusa
Mitad mujer y mitad ave que cantaba a los marineros|Sirena (griega)
Mitad hombre y mitad cabra|Sátiro
Caballo con un cuerno|Unicornio
Monstruo con partes de león, cabra y serpiente|Quimera
Reptil que mata con la mirada|Basilisco
Calamar gigante de las leyendas nórdicas|Kraken
Espíritu de la naturaleza en forma de joven mujer|Ninfa
Hombre que se convierte en lobo|Lobizón u hombre lobo
@¿Qué héroe o personaje mitológico hizo esto: {k}?||3
Realizó doce trabajos|Hércules
Mató a la Medusa|Perseo
Mató al Minotauro|Teseo
Buscó el vellocino de oro|Jasón
Volvió a Ítaca tras diez años|Ulises
Era vulnerable solo en el talón|Aquiles
Robó el fuego para los humanos|Prometeo
Abrió la caja de todos los males|Pandora
Voló con alas de cera cerca del sol|Ícaro
Construyó el laberinto de Creta|Dédalo
Se enamoró de su reflejo|Narciso
Bajó al inframundo a buscar a Eurídice|Orfeo
Sostiene el cielo sobre sus hombros|Atlas
Empuja eternamente una roca cuesta arriba|Sísifo
Convertía en oro lo que tocaba|Midas
Resolvió el enigma de la esfinge|Edipo
Huyó de Troya y llegó al Lacio|Eneas
Fundó Roma según la leyenda|Rómulo
## cultura
@¿En qué ciudad está {k}?|¿Qué monumento o edificio famoso está en {v}?|2
La Torre Eiffel|París|1
El Arco de Triunfo|París|2
El Museo del Louvre|París|1
El Coliseo|Roma|1
La Fontana di Trevi|Roma|2
El Big Ben|Londres|1
El Palacio de Buckingham|Londres|2
La Torre de Londres|Londres|2
La Sagrada Familia|Barcelona|1
El Parque Güell|Barcelona|2
La Alhambra|Granada|2
El Museo del Prado|Madrid|2
La Puerta de Brandeburgo|Berlín|2
La Puerta de Alcalá|Madrid|3
El Partenón|Atenas|1
La Torre de Pisa|Pisa|1
El Duomo de Brunelleschi|Florencia|3
La Basílica de San Marcos|Venecia|2
La Plaza Roja|Moscú|2
Santa Sofía|Estambul|2
La Estatua de la Libertad|Nueva York|1
El Empire State|Nueva York|2
El puente Golden Gate|San Francisco|1
La Casa Blanca|Washington|1
El Cristo Redentor|Río de Janeiro|1
El Pan de Azúcar|Río de Janeiro|2
La Ópera de Sídney|Sídney|1
La Ciudad Prohibida|Pekín|2
El Taj Mahal|Agra|2
Burj Khalifa|Dubái|1
Las Torres Petronas|Kuala Lumpur|2
El Obelisco|Buenos Aires|1
El Teatro Colón|Buenos Aires|1
El Monumento a la Bandera|Rosario|1
La Casa Histórica de la Independencia|San Miguel de Tucumán|1
La Manzana Jesuítica|Córdoba|2
El Cerro de la Gloria|Mendoza|2
La Catedral de La Plata|La Plata|2
El Palacio Legislativo|Montevideo|3
La Moneda|Santiago de Chile|2
El Zócalo|Ciudad de México|2
La Sirenita de bronce|Copenhague|2
El Manneken Pis|Bruselas|2
El Atomium|Bruselas|3
La Torre de Belém|Lisboa|3
Los canales y la casa de Ana Frank|Ámsterdam|2
El Kremlin|Moscú|2
La Acrópolis|Atenas|1
El Castillo de Praga|Praga|3
@¿Qué idioma oficial se habla en {k}?||2
Brasil|Portugués
Portugal|Portugués
Mozambique|Portugués
Angola|Portugués
Austria|Alemán
Bélgica (en Flandes)|Neerlandés
Países Bajos|Neerlandés
Senegal|Francés
Egipto|Árabe
Irán|Persa
Israel|Hebreo
Grecia|Griego
Turquía|Turco
Japón|Japonés
Corea del Sur|Coreano
Vietnam|Vietnamita
Tailandia|Tailandés
Kenia|Suajili e inglés
Etiopía|Amhárico
Islandia|Islandés
Hungría|Húngaro
Finlandia|Finés y sueco
Paraguay|Español y guaraní
Bolivia|Español y lenguas originarias como quechua y aimara
@¿Qué celebración es {k}?||2
el Día de Muertos|Fiesta mexicana que honra a los difuntos con altares
el Año Nuevo chino|Fiesta del calendario lunar con dragones y faroles
Diwali|Fiesta hindú de las luces
Holi|Fiesta hindú de los colores
Janucá|Fiesta judía de las luces que dura ocho días
Ramadán|Mes musulmán de ayuno
el Inti Raymi|Fiesta inca del sol en el solsticio
el Oktoberfest|Fiesta de la cerveza de Múnich
San Fermín|Fiesta de Pamplona con encierros de toros
La Tomatina|Fiesta de Buñol en la que se tiran tomates
Thanksgiving|Día de Acción de Gracias en EE. UU.
el carnaval de Oruro|Carnaval boliviano con la Diablada
la Fiesta de la Pachamama|Ofrenda andina a la Madre Tierra en agosto
la Fiesta Nacional de la Vendimia|Celebración mendocina de la cosecha de uva
el Día de la Tradición|Homenaje argentino al gaucho el 10 de noviembre
## palabras
@¿Cuál es un sinónimo de «{k}»?||2
abundante|copioso
diminuto|minúsculo
astuto|sagaz
terco|testarudo
valiente|audaz
miedoso|temeroso
alegre|jovial
triste|apesadumbrado
generoso|desprendido
tacaño|avaro
honesto|íntegro
mentiroso|embustero
rápido|raudo
lento|parsimonioso
antiguo|vetusto
nuevo|flamante
bello|hermoso
feo|horrendo
tonto|necio
oscuro|lóbrego
claro|diáfano
cansado|exhausto
enojado|iracundo
tranquilo|sereno
famoso|célebre
pobre|indigente
rico|acaudalado
ruido|estruendo
silencio|mutismo
comienzo|inicio
final|desenlace
error|equivocación
regalo|obsequio
miedo|pavor
alegría|regocijo
tristeza|congoja
enemigo|adversario
amigo|compañero
casa|vivienda
camino|sendero
lluvia|precipitación
ayudar|auxiliar
mirar|contemplar
caminar|andar
hablar|conversar
odiar|aborrecer
querer|amar
destruir|demoler
construir|edificar
esconder|ocultar
empezar|comenzar
terminar|concluir
@¿Cuál es el antónimo de «{k}»?||2
generoso|avaro
valiente|cobarde
alegre|triste
abundante|escaso
antiguo|moderno
oscuro|luminoso
fácil|difícil
cerca|lejos
entrada|salida
amigo|enemigo
verdad|mentira
victoria|derrota
paz|guerra
orden|caos
ganar|perder
comprar|vender
encender|apagar
aceptar|rechazar
amar|odiar
construir|destruir
recordar|olvidar
aparecer|desaparecer
sumar|restar
subir|bajar
nacer|morir
humilde|soberbio
optimista|pesimista
activo|pasivo
dulce|amargo
duro|blando
grueso|delgado
máximo|mínimo
superior|inferior
interior|exterior
anterior|posterior
presente|ausente
público|privado
legal|ilegal
visible|invisible
temprano|tarde
@¿Qué significa la palabra «{k}»?||3
efímero|Que dura poco
ubicuo|Que está en todas partes
inefable|Que no se puede expresar con palabras
lacónico|Breve, de pocas palabras
prístino|Puro, original
perenne|Que dura siempre o mucho
pusilánime|Falto de ánimo, cobarde
melifluo|Excesivamente dulce o delicado
acérrimo|Muy tenaz o extremo
baladí|De poca importancia
conspicuo|Ilustre, notable
denodado|Esforzado, valiente
exiguo|Escaso
fehaciente|Que prueba algo de forma indudable
inexorable|Que no se puede evitar ni detener
inocuo|Que no hace daño
idóneo|Adecuado
jactancioso|Que presume de sí mismo
loable|Digno de alabanza
mendaz|Mentiroso
nimio|Insignificante
obsoleto|Anticuado, que ya no se usa
perspicaz|Que entiende con agudeza
quimera|Ilusión imposible
recóndito|Muy escondido
sosegado|Tranquilo
taciturno|Callado y melancólico
ufano|Orgulloso, satisfecho
vehemente|Apasionado, impetuoso
zalamero|Que halaga en exceso
abnegado|Que se sacrifica por otros
belicoso|Inclinado a la pelea
cándido|Ingenuo, sin malicia
diligente|Cuidadoso y rápido para hacer las cosas
elocuente|Que habla con facilidad y convence
furtivo|Que se hace a escondidas
garrulo|Que habla demasiado
hosco|Áspero, poco sociable
ínfulas|Aires de importancia
lúgubre|Triste, fúnebre
mezquino|Tacaño, ruin
nefasto|Desgraciado, funesto
onomatopeya|Palabra que imita un sonido
paupérrimo|Muy pobre
rimbombante|Ostentoso, aparatoso
somnoliento|Con sueño
tozudo|Terco
ecuánime|Imparcial, equilibrado
## refranes
@Completá el refrán: «{k}…»||2
A buen hambre|no hay pan duro
A caballo regalado|no se le miran los dientes
A Dios rogando|y con el mazo dando
A falta de pan|buenas son tortas
A palabras necias|oídos sordos
Al mal tiempo|buena cara
Al pan, pan|y al vino, vino
Cada oveja|con su pareja
Camarón que se duerme|se lo lleva la corriente
Cría cuervos|y te sacarán los ojos
Cuando el río suena|agua trae
De tal palo|tal astilla
Del dicho al hecho|hay mucho trecho
Dime con quién andas|y te diré quién eres
Donde manda capitán|no manda marinero
El hábito|no hace al monje
El que mucho abarca|poco aprieta
El que no llora|no mama
El que parte y reparte|se queda con la mejor parte
El que se fue a Sevilla|perdió su silla
En boca cerrada|no entran moscas
En casa de herrero|cuchillo de palo
Más vale pájaro en mano|que cien volando
Más vale tarde|que nunca
Más vale solo|que mal acompañado
No hay mal|que dure cien años
No hay peor ciego|que el que no quiere ver
No por mucho madrugar|amanece más temprano
Ojos que no ven|corazón que no siente
Perro que ladra|no muerde
Quien siembra vientos|recoge tempestades
Zapatero|a tus zapatos
A rey muerto|rey puesto
Agua que no has de beber|déjala correr
Al que madruga|Dios lo ayuda
Barriga llena|corazón contento
Cada loco|con su tema
Del árbol caído|todos hacen leña
Dios los cría|y ellos se juntan
El que avisa|no traiciona
En el país de los ciegos|el tuerto es rey
Hijo de tigre|overo ha de ser
La curiosidad|mató al gato
Lo que no mata|engorda
Muerto el perro|se acabó la rabia
Ojo por ojo|diente por diente
Poderoso caballero|es don Dinero
Quien ríe último|ríe mejor
Quien bien te quiere|te hará llorar
Siempre que llovió|paró
Tanto va el cántaro a la fuente|que al final se rompe
Una golondrina|no hace verano
A lo hecho|pecho
Ladrón que roba a ladrón|tiene cien años de perdón
No hay que buscarle|la quinta pata al gato
Las paredes|oyen
Más sabe el diablo por viejo|que por diablo
El que con lobos anda|a aullar se enseña
No dejes para mañana|lo que puedas hacer hoy
Genio y figura|hasta la sepultura
Gato con guantes|no caza ratones
Aunque la mona se vista de seda|mona se queda
Por la boca|muere el pez
El que busca|encuentra
Desgraciado en el juego|afortunado en amores
Mal de muchos|consuelo de tontos
Cuentas claras|conservan la amistad
Al que le quepa el sayo|que se lo ponga
Los últimos|serán los primeros
Más vale maña|que fuerza
Entre bueyes|no hay cornadas
Quien tiene un amigo|tiene un tesoro
Querer es|poder
## argentina
@¿Qué se conmemora el {k} en Argentina?|¿Qué día se conmemora {v}?|2
25 de mayo|La Revolución de Mayo|1
9 de julio|La Declaración de la Independencia|1
20 de junio|El Día de la Bandera (paso a la inmortalidad de Belgrano)|1
17 de agosto|El paso a la inmortalidad de San Martín|2
2 de abril|El Día del Veterano y de los Caídos en Malvinas|1
24 de marzo|El Día de la Memoria por la Verdad y la Justicia|1
12 de octubre|El Día del Respeto a la Diversidad Cultural|2
20 de noviembre|El Día de la Soberanía Nacional|2
11 de septiembre|El Día del Maestro|1
21 de septiembre|El Día del Estudiante|1
10 de noviembre|El Día de la Tradición|2
17 de junio|El paso a la inmortalidad de Güemes|3
1 de mayo|El Día del Trabajador|1
8 de diciembre|El Día de la Inmaculada Concepción|2
@¿Qué apodo tenía o tiene {k}?||3
Domingo F. Sarmiento|El padre del aula
José de San Martín|El Libertador o el Padre de la Patria
Juan Facundo Quiroga|El Tigre de los Llanos
Ángel Vicente Peñaloza|El Chacho
Hipólito Yrigoyen|El Peludo
Juan Manuel de Rosas|El Restaurador de las Leyes
Eva Perón|Evita
Carlos Gardel|El Zorzal Criollo
Diego Maradona|El Pibe de Oro
Lionel Messi|La Pulga
Juan Manuel Fangio|El Chueco
Carlos Monzón|Escopeta
Ubaldo Fillol|El Pato
Hugo Gatti|El Loco
Gabriel Batistuta|Batigol
Sergio Agüero|El Kun
Emanuel Ginóbili|Manu
Aníbal Troilo|Pichuco
Roberto Goyeneche|El Polaco
Mercedes Sosa|La Negra
Luis Alberto Spinetta|El Flaco
Ricardo Bochini|El Bocha
@¿Qué es o fue {k}?||2
el Cabildo de Buenos Aires|La sede del gobierno colonial porteño
la Casa Rosada|La sede del Poder Ejecutivo
el Congreso de la Nación|La sede del Poder Legislativo
la Pirámide de Mayo|El monumento más antiguo de la ciudad de Buenos Aires
la Casa de Tucumán|El lugar donde se declaró la independencia
el Monumento a la Bandera|Un memorial en Rosario donde se izó la bandera
el Cerro de la Gloria|Un monumento al Ejército de los Andes en Mendoza
la Quebrada de Humahuaca|Un valle jujeño Patrimonio de la Humanidad
la Manzana Jesuítica|Un conjunto de edificios jesuitas en Córdoba
las Misiones Jesuíticas Guaraníes|Ruinas de reducciones en Misiones
Cueva de las Manos|Pinturas rupestres en Santa Cruz
Ischigualasto|Un parque con fósiles de dinosaurios en San Juan
la Trochita|Un tren a vapor de trocha angosta en Chubut
el Tren a las Nubes|Un tren turístico salteño que llega a 4.200 m
el Camino de los Siete Lagos|Una ruta escénica entre San Martín de los Andes y Villa La Angostura
la Ruta 40|La ruta más larga del país, paralela a los Andes
## provincias
@¿En qué provincia está {k}?|¿Qué ciudad o lugar está en {v}?|2
Mar del Plata|Buenos Aires|1
Tandil|Buenos Aires|1
Bahía Blanca|Buenos Aires|1
Olavarría|Buenos Aires|2
Junín (la cabecera de partido bonaerense)|Buenos Aires|3
Pergamino|Buenos Aires|2
San Nicolás de los Arroyos|Buenos Aires|2
Carmen de Patagones|Buenos Aires|3
Villa Carlos Paz|Córdoba|1
Río Cuarto|Córdoba|1
San Francisco (la del este cordobés)|Córdoba|3
Mina Clavero|Córdoba|2
Capilla del Monte|Córdoba|2
Jesús María|Córdoba|2
Cosquín|Córdoba|1
Rosario|Santa Fe|1
Venado Tuerto|Santa Fe|2
Esperanza|Santa Fe|3
Rafaela|Santa Fe|2
Paraná|Entre Ríos|1
Concepción del Uruguay|Entre Ríos|2
Federación|Entre Ríos|2
Victoria (la de las termas y el puente a Rosario)|Entre Ríos|3
Corrientes (ciudad)|Corrientes|1
Paso de los Libres|Corrientes|2
Mercedes (la puerta del Iberá)|Corrientes|3
Posadas|Misiones|1
El Soberbio|Misiones|3
San Ignacio (las ruinas jesuíticas)|Misiones|2
Resistencia|Chaco|1
Clorinda|Formosa|2
Santiago del Estero (ciudad)|Santiago del Estero|1
La Banda|Santiago del Estero|3
San Miguel de Tucumán|Tucumán|1
Concepción (la del sur tucumano)|Tucumán|3
Salta (ciudad)|Salta|1
Cachi|Salta|2
Iruya|Salta|2
Tartagal|Salta|3
San Salvador de Jujuy|Jujuy|1
La Quiaca|Jujuy|2
San Fernando del Valle de Catamarca|Catamarca|1
Tinogasta|Catamarca|3
Anillaco|La Rioja|3
Villa Unión (la de Talampaya)|La Rioja|3
San Juan (ciudad)|San Juan|1
Barreal|San Juan|3
Rodeo|San Juan|3
San Luis (ciudad)|San Luis|1
Potrero de los Funes|San Luis|2
Mendoza (ciudad)|Mendoza|1
Uspallata|Mendoza|2
Tunuyán|Mendoza|3
Santa Rosa|La Pampa|1
Neuquén (ciudad)|Neuquén|1
Junín de los Andes|Neuquén|2
Chos Malal|Neuquén|3
Villa Pehuenia|Neuquén|3
Viedma|Río Negro|1
General Roca|Río Negro|2
Las Grutas|Río Negro|2
Rawson|Chubut|2
Puerto Pirámides|Chubut|3
Gaiman, con sus casas de té galesas|Chubut|2
Trevelin|Chubut|3
Río Gallegos|Santa Cruz|1
Puerto San Julián|Santa Cruz|3
Los Antiguos|Santa Cruz|3
Perito Moreno (la ciudad)|Santa Cruz|3
Tolhuin|Tierra del Fuego|3
## futbol
@¿Qué apodo tiene el club {k}?|¿Qué club se conoce como «{v}»?|2
Boca Juniors|Xeneize|1
River Plate|Millonario|1
Racing Club|La Academia|1
Independiente|El Rojo|1
San Lorenzo|El Ciclón|1
Huracán|El Globo|1
Vélez Sarsfield|El Fortín|2
Argentinos Juniors|El Bicho|2
Estudiantes de La Plata|El Pincha|2
Gimnasia y Esgrima La Plata|El Lobo|2
Newell's Old Boys|La Lepra|2
Rosario Central|El Canalla|2
Lanús|El Granate|2
Banfield|El Taladro|2
Talleres de Córdoba|La T|2
Belgrano de Córdoba|El Pirata|2
Instituto|La Gloria|3
Colón|El Sabalero|2
Unión de Santa Fe|El Tatengue|3
Godoy Cruz|El Tomba|2
Atlético Tucumán|El Decano|2
San Martín de Tucumán|El Santo|3
Platense|El Calamar|2
Chacarita Juniors|El Funebrero|3
Ferro Carril Oeste|El Verdolaga|3
Atlanta|El Bohemio|3
Tigre|El Matador|2
Quilmes|El Cervecero|2
Arsenal de Sarandí|El Arse|3
Defensa y Justicia|El Halcón|2
Sarmiento de Junín|El Verde|3
Aldosivi|El Tiburón|3
Olimpo de Bahía Blanca|El Aurinegro|3
Central Córdoba de Santiago|El Ferroviario|3
@¿En qué ciudad tiene su sede el club {k}?||2
Newell's Old Boys|Rosario
Rosario Central|Rosario
Talleres|Córdoba
Belgrano|Córdoba
Colón|Santa Fe
Unión|Santa Fe
Godoy Cruz|Mendoza
Atlético Tucumán|San Miguel de Tucumán
Estudiantes|La Plata
Gimnasia y Esgrima|La Plata
Aldosivi|Mar del Plata
Olimpo|Bahía Blanca
Patronato|Paraná
Sarmiento|Junín
Central Córdoba|Santiago del Estero
Gimnasia y Esgrima de Jujuy|San Salvador de Jujuy
@¿Cómo se llama el estadio de {k}?||3
Boca Juniors|La Bombonera (Alberto J. Armando)
River Plate|El Monumental
Racing Club|El Cilindro (Presidente Perón)
Independiente|Libertadores de América
San Lorenzo|El Nuevo Gasómetro (Pedro Bidegain)
Huracán|Tomás Adolfo Ducó
Vélez Sarsfield|José Amalfitani
Rosario Central|El Gigante de Arroyito
Newell's Old Boys|Marcelo Bielsa (el Coloso del Parque)
Estudiantes|Jorge Luis Hirschi (UNO)
Talleres|Mario Alberto Kempes
Gimnasia y Esgrima La Plata|Juan Carmelo Zerillo (el Bosque)
Lanús|La Fortaleza (Ciudad de Lanús)
Banfield|Florencio Sola
Colón|Brigadier López (el Cementerio de los Elefantes)
## autos
@¿Qué marca fabrica el modelo {k}?|¿Cuál de estos modelos es de {v}?|2
Corolla|Toyota|1
Hilux|Toyota|1
Etios|Toyota|2
Gol|Volkswagen|1
Golf|Volkswagen|1
Amarok|Volkswagen|2
Vento|Volkswagen|2
Fiesta|Ford|1
Focus|Ford|2
Ranger|Ford|1
Falcon|Ford|1
Mustang|Ford|1
Corsa|Chevrolet|1
Onix|Chevrolet|2
Cruze|Chevrolet|2
Camaro|Chevrolet|2
S10|Chevrolet|2
Clio|Renault|1
Kangoo|Renault|2
Sandero|Renault|2
Duster|Renault|2
12 (el "Doce")|Renault|2
208|Peugeot|1
504|Peugeot|1
Partner|Peugeot|2
C3|Citroën|2
2CV|Citroën|2
Uno|Fiat|1
Palio|Fiat|1
Cronos|Fiat|1
128|Fiat|2
600 ("Fitito")|Fiat|1
Civic|Honda|1
Fit|Honda|2
Sentra|Nissan|2
Frontier|Nissan|2
Tucson|Hyundai|2
Model 3|Tesla|2
911|Porsche|2
Testarossa|Ferrari|2
Aventador|Lamborghini|3
Escarabajo|Volkswagen|1
Torino|IKA (Industrias Kaiser Argentina)|2
Rastrojero|IAME|3
@¿De qué país es la marca {k}?|¿Cuál de estas marcas de autos es de {v}?|2
Toyota|Japón|1
Honda|Japón|1
Nissan|Japón|1
Mazda|Japón|2
Subaru|Japón|2
Mitsubishi|Japón|2
Suzuki|Japón|2
Hyundai|Corea del Sur|2
Kia|Corea del Sur|2
Volkswagen|Alemania|1
BMW|Alemania|1
Mercedes-Benz|Alemania|1
Audi|Alemania|1
Porsche|Alemania|2
Opel|Alemania|2
Fiat|Italia|1
Ferrari|Italia|1
Lamborghini|Italia|1
Alfa Romeo|Italia|2
Maserati|Italia|2
Renault|Francia|1
Peugeot|Francia|1
Citroën|Francia|1
Ford|Estados Unidos|1
Chevrolet|Estados Unidos|1
Tesla|Estados Unidos|1
Jeep|Estados Unidos|2
Dodge|Estados Unidos|2
Volvo|Suecia|2
Saab|Suecia|3
Škoda|República Checa|3
SEAT|España|2
Rolls-Royce|Reino Unido|2
Jaguar|Reino Unido|2
Aston Martin|Reino Unido|2
Mini|Reino Unido|2
Land Rover|Reino Unido|2
BYD|China|2
Chery|China|3
Lada|Rusia|3
@¿Qué indica en el tablero del auto la luz o el instrumento {k}?||3
con forma de aceitera|Baja presión de aceite
con forma de batería|Falla de carga de la batería
con forma de termómetro en agua|Temperatura del motor alta
con forma de surtidor|Reserva de combustible
"ABS"|Falla del sistema antibloqueo de frenos
con un signo de exclamación en un círculo|Freno de mano puesto o problema de frenos
con forma de motor|Falla del motor o de emisiones
con una persona y un cinturón|Cinturón de seguridad sin abrochar
con forma de espiral (en motores diésel)|Precalentamiento de bujías
## naturaleza
@¿En qué provincia está el parque nacional {k}?|¿Qué parque nacional está en {v}?|2
Lanín|Neuquén|1
Los Arrayanes|Neuquén|2
Los Alerces|Chubut|2
Lago Puelo|Chubut|2
Los Glaciares|Santa Cruz|1
Perito Moreno (parque)|Santa Cruz|3
Monte León|Santa Cruz|3
Tierra del Fuego|Tierra del Fuego|1
Iguazú|Misiones|1
El Palmar|Entre Ríos|2
Pre-Delta|Entre Ríos|3
Chaco|Chaco|2
Río Pilcomayo|Formosa|3
Calilegua|Jujuy|2
Los Cardones|Salta|2
El Rey|Salta|3
Baritú|Salta|3
Talampaya|La Rioja|2
El Leoncito|San Juan|2
San Guillermo|San Juan|3
Sierra de las Quijadas|San Luis|2
Quebrada del Condorito|Córdoba|2
Lihué Calel|La Pampa|2
Campos del Tuyú|Buenos Aires|3
Ciervo de los Pantanos|Buenos Aires|3
Iberá|Corrientes|1
Mburucuyá|Corrientes|3
Copo|Santiago del Estero|3
Aconquija|Tucumán|3
@¿Qué es {k}?||2
el zonda|Un viento cálido y seco de Cuyo
el pampero|Un viento frío y seco del sudoeste
la sudestada|Un viento húmedo del sudeste que trae lluvias
el puelche|Un viento que cruza los Andes en la Patagonia norte
la helada|El congelamiento del rocío por frío nocturno
la escarcha|Hielo fino sobre superficies al amanecer
la garúa|Una lluvia muy fina
el granizo|Precipitación de bolitas de hielo
la neblina|Una niebla poco espesa
la canícula|La época más calurosa del año
el veranito de San Juan|Unos días templados en pleno invierno
la ola polar|Un período de frío extremo
la ciclogénesis|La formación de un ciclón o baja presión
@¿Qué tipo de planta o árbol es {k}?||3
el ombú|Una hierba gigante de la pampa
el ceibo|El árbol de la flor nacional
el quebracho colorado|Un árbol de madera durísima del Chaco
el algarrobo|Un árbol de vainas dulces del norte y centro
el lapacho|Un árbol de flores rosas del norte
el jacarandá|Un árbol de flores violetas
el palo borracho|Un árbol de tronco abultado y espinoso
el pehuén o araucaria|Un árbol andino de piñones comestibles
el alerce patagónico|Un árbol milenario de los bosques andinos
el arrayán|Un árbol de corteza color canela
la lenga|Un árbol patagónico cuyas hojas se ponen rojas en otoño
el cardón|Un cactus gigante del noroeste
la yerba mate|Un árbol cuya hoja se usa para el mate
el caldén|Un árbol típico de La Pampa
el tala|Un árbol espinoso de la pampa y el espinal
el sauce criollo|Un árbol nativo de las orillas de ríos
el irupé|Una planta acuática de hojas enormes
el camalote|Una planta acuática flotante del litoral
la jarilla|Un arbusto resinoso de las zonas áridas
el coirón|Un pasto duro de la estepa patagónica
## historietas
@¿Quién creó a {k}?|¿Cuál de estos personajes creó {v}?|2
Mafalda|Quino|1|arg
Patoruzú|Dante Quinterno|1|arg
Isidoro Cañones|Dante Quinterno|2|arg
Clemente|Caloi|2|arg
Inodoro Pereyra|Roberto Fontanarrosa|2|arg
Boogie el aceitoso|Roberto Fontanarrosa|2|arg
Hijitus|Manuel García Ferré|2|arg
Anteojito|Manuel García Ferré|2|arg
Petete|Manuel García Ferré|2|arg
Larguirucho|Manuel García Ferré|3|arg
Don Fulgencio|Lino Palacio|3|arg
Ramona|Lino Palacio|3|arg
El Eternauta|Héctor G. Oesterheld|2|arg
Mort Cinder|Héctor G. Oesterheld|3|arg
Nippur de Lagash|Robin Wood|3|arg
Gaturro|Nik|1|arg
Macanudo|Liniers|2|arg
Diógenes y el Linyera|Tabaré y Jorge Guinzburg|3|arg
Mickey Mouse|Walt Disney y Ub Iwerks|1|usa
Superman|Jerry Siegel y Joe Shuster|2|usa
Batman|Bob Kane y Bill Finger|2|usa
Spider-Man|Stan Lee y Steve Ditko|1|usa
Los 4 Fantásticos|Stan Lee y Jack Kirby|2|usa
Capitán América|Joe Simon y Jack Kirby|3|usa
Snoopy y Charlie Brown|Charles M. Schulz|2|usa
Garfield|Jim Davis|2|usa
Calvin y Hobbes|Bill Watterson|2|usa
Popeye|E. C. Segar|3|usa
Los Simpson|Matt Groening|1|usa
Bob Esponja|Stephen Hillenburg|2|usa
Tintín|Hergé|2|eur
Astérix|René Goscinny y Albert Uderzo|2|eur
Los Pitufos|Peyo|2|eur
Lucky Luke|Morris|3|eur
Mortadelo y Filemón|Francisco Ibáñez|2|eur
Corto Maltés|Hugo Pratt|3|eur
Goku (Dragon Ball)|Akira Toriyama|1|jap
Astro Boy|Osamu Tezuka|2|jap
Naruto|Masashi Kishimoto|2|jap
Luffy (One Piece)|Eiichirō Oda|2|jap
Doraemon|Fujiko F. Fujio|2|jap
Sailor Moon|Naoko Takeuchi|3|jap
Pikachu (Pokémon)|Satoshi Tajiri|2|jap
@¿Cuál es la identidad secreta de {k}?|¿Qué superhéroe es {v}?|2
Superman|Clark Kent|1
Batman|Bruce Wayne|1
Spider-Man|Peter Parker|1
Iron Man|Tony Stark|1
Capitán América|Steve Rogers|2
Hulk|Bruce Banner|2
La Mujer Maravilla|Diana Prince|2
Flash|Barry Allen|2
Linterna Verde|Hal Jordan|3
Aquaman|Arthur Curry|3
Pantera Negra|T'Challa|2
Daredevil|Matt Murdock|3
Ant-Man|Scott Lang|3
Doctor Strange|Stephen Strange|2
Batichica|Barbara Gordon|3
Robin|Dick Grayson|3
Wolverine|Logan|2
Viuda Negra|Natasha Romanoff|2
Supergirl|Kara Zor-El|3
Ojo de Halcón|Clint Barton|3
@¿De qué historieta o dibujo es el personaje {k}?||2
Susanita|Mafalda
Felipe|Mafalda
Manolito|Mafalda
Miguelito|Mafalda
Isidorito|Patoruzito
Upa|Patoruzú
Mendieta|Inodoro Pereyra
Pucho|Hijitus
Profesor Neurus|Hijitus
Pablo Mármol|Los Picapiedra
Bam-Bam|Los Picapiedra
Súper Sónico|Los Supersónicos
Shaggy|Scooby-Doo
Patricio Estrella|Bob Esponja
Calamardo|Bob Esponja
Milhouse|Los Simpson
Señor Burns|Los Simpson
Obélix|Astérix
Milú|Tintín
Capitán Haddock|Tintín
Papá Pitufo|Los Pitufos
Gargamel|Los Pitufos
Linus|Peanuts (Snoopy)
Woodstock|Peanuts (Snoopy)
Odie|Garfield
Olivia|Popeye
Brutus|Popeye
Vegeta|Dragon Ball
Nobita|Doraemon
Sasuke|Naruto
## espectaculos
@¿En qué obra aparece el personaje {k}?||3
Papageno|La flauta mágica
Fígaro|El barbero de Sevilla
Cio-Cio-San|Madama Butterfly
Violetta Valéry|La traviata
Mimí|La bohème
Radamés|Aida
Odette|El lago de los cisnes
Clara|El cascanueces
Giselle|Giselle
Christine Daaé|El fantasma de la ópera
Jean Valjean|Los miserables
Grizabella|Cats
Mamá Cora|Esperando la carroza
La nona|La nona
Bernarda Alba|La casa de Bernarda Alba
Segismundo|La vida es sueño
Vladimir y Estragón|Esperando a Godot
Nora Helmer|Casa de muñecas
Willy Loman|La muerte de un viajante
Blanche DuBois|Un tranvía llamado Deseo
@¿Quién escribió la obra de teatro {k}?|¿Cuál de estas obras de teatro escribió {v}?|2
Romeo y Julieta|William Shakespeare|1
Hamlet (obra de teatro)|William Shakespeare|1
Sueño de una noche de verano (comedia)|William Shakespeare|2
La casa de Bernarda Alba|Federico García Lorca|2
Yerma|Federico García Lorca|3
La vida es sueño (drama)|Pedro Calderón de la Barca|2
Don Juan Tenorio|José Zorrilla|3
Casa de muñecas|Henrik Ibsen|2
Un enemigo del pueblo|Henrik Ibsen|3
La gaviota|Antón Chéjov|3
El jardín de los cerezos|Antón Chéjov|3
Esperando a Godot|Samuel Beckett|2
La cantante calva|Eugène Ionesco|3
Tartufo|Molière|2
El avaro|Molière|2
La muerte de un viajante|Arthur Miller|3
Un tranvía llamado Deseo|Tennessee Williams|3
Edipo rey (tragedia)|Sófocles|2
Medea|Eurípides|3
M'hijo el dotor|Florencio Sánchez|3
Barranca abajo|Florencio Sánchez|3
La nona|Roberto Cossa|2
Stéfano|Armando Discépolo|3
El campo|Griselda Gambaro|3
Esperando la carroza|Jacobo Langsner|3
Las de Barranco|Gregorio de Laferrère|3
@¿Qué es {k} en un teatro?||2
el telón|La cortina que cubre el escenario
la platea|La zona de butacas frente al escenario
el palco|Un balcón privado para pocos espectadores
el pullman|Las butacas de los pisos altos al frente
el camarín|La sala donde se preparan los artistas
el foso de la orquesta|El lugar bajo y delante del escenario para los músicos
la tramoya|La maquinaria para cambiar decorados
el proscenio|La parte del escenario más cercana al público
la bambalina|Una tira de tela que oculta la parte alta del escenario
el apuntador|Quien sopla el texto a los actores
el utilero|Quien prepara los objetos de escena
el escenógrafo|Quien diseña los decorados
el boletero|Quien vende las entradas
el acomodador|Quien guía al público hasta su butaca
el bis|La repetición de un número pedida por el público
## espacio
@¿Qué es {k}?||2
una galaxia|Un enorme conjunto de estrellas, gas y polvo
una nebulosa|Una nube de gas y polvo en el espacio
un cometa|Un cuerpo de hielo y polvo que forma una cola cerca del Sol
un asteroide|Un cuerpo rocoso que orbita el Sol
un meteoro|El brillo de una roca que arde en la atmósfera
un meteorito|Una roca espacial que llega al suelo
un planeta enano|Un cuerpo redondo que no limpió su órbita, como Plutón
una estrella de neutrones|El núcleo ultradenso que queda tras una supernova
un púlsar|Una estrella de neutrones que emite pulsos regulares
un cuásar|El centro extremadamente brillante de una galaxia lejana
un exoplaneta|Un planeta que orbita otra estrella
un año luz|La distancia que recorre la luz en un año
una unidad astronómica|La distancia media entre la Tierra y el Sol
el cinturón de asteroides|Una zona con muchos asteroides entre Marte y Júpiter
el cinturón de Kuiper|Una región de cuerpos helados más allá de Neptuno
la nube de Oort|Una nube lejanísima de cometas que rodea al sistema solar
un equinoccio|El momento en que el día y la noche duran casi lo mismo
un solsticio|El día más largo o más corto del año
el perihelio|El punto de la órbita más cercano al Sol
el afelio|El punto de la órbita más lejano al Sol
la órbita geoestacionaria|Una órbita donde un satélite gira al ritmo de la Tierra
la Vía Láctea|La galaxia donde está el sistema solar
una constelación|Un grupo de estrellas que forma una figura imaginaria
la eclíptica|El camino aparente del Sol en el cielo durante el año
@¿Cuántas lunas conocidas tiene aproximadamente {k}?||3
la Tierra|1
Marte|2
Mercurio|0
Venus|0
Plutón|5
@¿Cuál es el planeta {k}?|¿Qué característica tiene {v}?|2
más grande|Júpiter
más chico|Mercurio
más caliente|Venus
más frío en promedio|Urano
con anillos más visibles|Saturno
más denso|Tierra
de color rojizo por el óxido de hierro|Marte
que gira de costado|Urano
con los vientos más fuertes|Neptuno
más cercano a la Tierra en promedio|Mercurio
## tecnologia
@¿En qué año aproximadamente apareció {k}?||3
la World Wide Web pública|1991
el primer iPhone|2007
Google|1998
Facebook|2004
YouTube|2005
WhatsApp|2009
Instagram|2010
Wikipedia|2001
el primer correo electrónico con @|1971
el disco compacto (CD)|1982
el primer mensaje de texto SMS|1992
Android|2008
Windows 95|1995
la PlayStation original|1994
el Game Boy|1989
ChatGPT|2022
la computadora personal IBM PC|1981
el Macintosh|1984
Twitter|2006
TikTok (internacional)|2017
Netflix como streaming|2007
@¿Qué hace un {k}?||2
procesador|Ejecuta las instrucciones de los programas
disco rígido|Guarda datos de forma permanente
módem|Convierte la señal para conectarse a internet
router|Reparte la conexión entre dispositivos
monitor|Muestra la imagen
escáner|Digitaliza documentos e imágenes
servidor|Ofrece servicios o datos a otras computadoras
navegador|Permite ver páginas web
antivirus|Detecta y elimina programas maliciosos
firewall|Filtra conexiones de red
compilador|Traduce código a lenguaje de máquina
sistema operativo|Administra el hardware y los programas
motor de búsqueda|Encuentra páginas en internet
gestor de contraseñas|Guarda claves de forma segura
## argentina
@¿Quién fue o es {k}?||2
René Favaloro|Cirujano que desarrolló el bypass coronario
Bernardo Houssay|Primer Nobel de ciencias argentino, en Medicina
Luis Federico Leloir|Premio Nobel de Química de 1970
César Milstein|Nobel de Medicina por los anticuerpos monoclonales
Adolfo Pérez Esquivel|Premio Nobel de la Paz en 1980
Carlos Saavedra Lamas|Primer Nobel de la Paz latinoamericano, en 1936
Cecilia Grierson|La primera médica argentina
Alicia Moreau de Justo|Médica y luchadora por los derechos de la mujer
Julieta Lanteri|Primera mujer que votó en Argentina, en 1911
Juana Manso|Educadora y pionera del feminismo en el siglo XIX
Francisco Pascasio Moreno|El Perito Moreno, explorador de la Patagonia
Jorge Newbery|Pionero de la aviación argentina
Luis Piedrabuena|Marino que defendió la soberanía en la Patagonia
Guillermo Brown|Almirante y padre de la Armada argentina
Juan Bautista Alberdi|Autor de las Bases para la Constitución
Mariquita Sánchez de Thompson|Patriota en cuya casa se cantó el Himno
Remedios de Escalada|Esposa de San Martín
María Remedios del Valle|La "Madre de la Patria", soldado afroargentina
Quino|Dibujante creador de Mafalda
Astor Piazzolla|Revolucionó el tango con el nuevo tango
Atahualpa Yupanqui|Gran referente del folklore argentino
Mercedes Sosa|La voz más famosa del folklore argentino
Jorge Luis Borges|Escritor de Ficciones y El Aleph
Papa Francisco|Jorge Bergoglio, primer papa latinoamericano
Lionel Messi|Capitán campeón del mundo en 2022
Diego Maradona|Capitán campeón del mundo en 1986
Manuel Belgrano|Creador de la bandera
## curiosos
@¿Cuál es el récord: {k}?||3
el animal más grande que existió|La ballena azul
el animal terrestre más rápido|El guepardo
el ave más rápida en picada|El halcón peregrino
el ave más grande|El avestruz
el animal más venenoso del mar|La avispa de mar (medusa de caja)
el árbol más alto del mundo|La secuoya roja de California
el ser vivo más pesado|Un bosque clonal de álamos (Pando)
el lugar más seco de la Tierra fuera de los polos|El desierto de Atacama
el lugar habitado más frío|Oimiakón, en Siberia
la montaña más alta desde el nivel del mar|El Everest
la montaña más alta desde su base|El Mauna Kea
el lago más profundo|El Baikal
la cascada más alta|El Salto Ángel
el país más chico|El Vaticano
el país con más habitantes|La India
el idioma con más hablantes nativos|El chino mandarín
el libro más traducido|La Biblia
el edificio más alto|El Burj Khalifa
el océano más profundo|El Pacífico
el punto más profundo del océano|La fosa de las Marianas
la isla más grande|Groenlandia
el río más caudaloso|El Amazonas
la flor más grande|La Rafflesia arnoldii
el pez más grande|El tiburón ballena
el huevo más grande|El de avestruz
## historia
@¿Quién fue el líder o protagonista de {k}?|¿De qué hecho histórico fue protagonista {v}?|2
la Revolución cubana|Fidel Castro|1
la Revolución rusa de octubre|Lenin|2
la independencia de la India|Mahatma Gandhi|1
la unificación de Alemania en 1871|Otto von Bismarck|3
la unificación de Italia (expedición de los Mil)|Giuseppe Garibaldi|3
la Reforma protestante|Martín Lutero|2
la conquista de México|Hernán Cortés|1
la conquista del Perú|Francisco Pizarro|1
la primera vuelta al mundo (completada)|Juan Sebastián Elcano|3
la llegada a la India por mar en 1498|Vasco da Gama|2
el primer viaje a América|Cristóbal Colón|1
la expedición que llegó primero al Polo Sur|Roald Amundsen|2
el primer ascenso confirmado al Everest|Edmund Hillary y Tenzing Norgay|2
la Revolución mexicana en el sur|Emiliano Zapata|2
la Revolución mexicana en el norte|Pancho Villa|2
el Imperio francés del siglo XIX|Napoleón Bonaparte|1
la campaña libertadora del norte de Sudamérica|Simón Bolívar|1
el Cruce de los Andes|José de San Martín|1
la creación de la bandera argentina|Manuel Belgrano|1
el éxodo jujeño de 1812|Manuel Belgrano|3
la Conquista del Desierto de 1879|Julio Argentino Roca|2
la Revolución de 1890 (del Parque)|Leandro N. Alem|3
el movimiento por los derechos civiles en EE. UU.|Martin Luther King|1
el fin del apartheid en Sudáfrica|Nelson Mandela|1
la perestroika en la Unión Soviética|Mijaíl Gorbachov|2
el New Deal en Estados Unidos|Franklin D. Roosevelt|3
la Larga Marcha china|Mao Zedong|2
la independencia de Brasil en 1822|Pedro I|3
la independencia de Chile|Bernardo O'Higgins|2
la independencia de Cuba (como prócer intelectual)|José Martí|2
la batalla de Trafalgar (vencedor)|Horatio Nelson|3
la batalla de Waterloo (vencedor británico)|Duque de Wellington|3
el Imperio mongol|Gengis Kan|1
el Imperio macedonio|Alejandro Magno|1
la expansión del Imperio inca|Pachacútec|3
la rebelión de 1780 en el Perú|Túpac Amaru II|2
la resistencia mapuche en el siglo XVI|Lautaro|2
el Plan Marshall|George Marshall|3
@¿En qué siglo ocurrió {k}?||2
la caída de Constantinopla|Siglo XV
la Revolución francesa|Siglo XVIII
la Revolución de Mayo|Siglo XIX
la construcción de las pirámides de Guiza|Siglo XXVI a. C.
el nacimiento de Mahoma|Siglo VI
la coronación de Carlomagno|Siglo VIII
la primera cruzada|Siglo XI
la peste negra en Europa|Siglo XIV
la invención de la imprenta de Gutenberg|Siglo XV
la Revolución industrial británica (inicio)|Siglo XVIII
la Primera Guerra Mundial|Siglo XX
la vida de Julio César|Siglo I a. C.
la fundación de Buenos Aires por Garay|Siglo XVI
la batalla de Hastings|Siglo XI
la Reforma protestante|Siglo XVI
la vida de Sócrates|Siglo V a. C.
la llegada del hombre a la Luna|Siglo XX
el atentado a las Torres Gemelas|Siglo XXI
la Carta Magna inglesa|Siglo XIII
la Guerra de los Treinta Años|Siglo XVII
## cultura
@¿Qué significa la expresión latina «{k}»?|¿Cómo se dice en latín «{v}»?|3
carpe diem|Aprovecha el día
alea iacta est|La suerte está echada
veni, vidi, vici|Llegué, vi, vencí
in vino veritas|En el vino está la verdad
mens sana in corpore sano|Mente sana en cuerpo sano
ad honorem|Sin cobrar, por el honor
a priori|Antes de la experiencia
a posteriori|Después de la experiencia
ipso facto|En el acto, inmediatamente
per cápita|Por cabeza, por persona
grosso modo|A grandes rasgos
in situ|En el lugar
statu quo|El estado actual de las cosas
sui generis|Único en su género
alter ego|Otro yo
lapsus|Un error involuntario
déficit|Falta o escasez
ad infinitum|Hasta el infinito
mea culpa|Por mi culpa
vox populi|La voz del pueblo
tempus fugit|El tiempo vuela
memento mori|Recuerda que vas a morir
quid pro quo|Una cosa por otra
non plus ultra|No más allá
@¿De dónde es típico {k}?|¿Qué es típico de {v}?|2
el kimono|Japón|1
el sari|India|2
el kilt o falda escocesa|Escocia|1
el sombrero mexicano de ala ancha (charro)|México|1
el poncho salteño|Argentina|2
la boina vasca|España|2
el fez|Marruecos|3
el flamenco|España|1
el tango|Argentina|1
la samba|Brasil|1
la cueca|Chile|2
el vals vienés|Austria|2
el sirtaki|Grecia|3
la danza del vientre|Egipto|3
el hula|Hawái|2
el haka|Nueva Zelanda|2
la tarantela|Italia|3
la polca|República Checa|3
el bolero|Cuba|3
el mariachi|México|1
la gaita escocesa|Escocia|2
el didgeridoo|Australia|3
el sitar|India|3
el balalaika|Rusia|3
el ukelele|Hawái|2
el origami|Japón|1
la ópera de Pekín|China|2
el teatro kabuki|Japón|3
@¿Qué es {k}?||2
el Grammy|Un premio a la música
el Óscar|Un premio al cine
el Emmy|Un premio a la televisión
el Pulitzer|Un premio al periodismo y las letras
el Premio Cervantes|Un premio a la literatura en español
el Martín Fierro|Un premio a la radio y la televisión argentinas
el Konex|Un premio argentino a personalidades destacadas
el Balón de Oro|Un premio al mejor futbolista
el Nobel|Un premio a la ciencia, la literatura y la paz
la Palma de Oro|El premio mayor del Festival de Cannes
el Goya|Un premio al cine español
el Tony|Un premio al teatro de Broadway
el Clarín de novela|Un premio literario argentino
el Gardel|Un premio a la música argentina
el Cóndor de Plata|Un premio al cine argentino
## palabras
@¿Qué palabra significa «{v}»?|¿Qué significa la palabra «{k}»?|3
pleonasmo|Repetición innecesaria de palabras
oxímoron|Unión de dos palabras de sentido opuesto
eufemismo|Palabra suave para decir algo duro
hipérbole|Exageración intencional
metáfora|Identificación de una cosa con otra por semejanza
palíndromo|Palabra que se lee igual al revés
neologismo|Palabra nueva en un idioma
arcaísmo|Palabra que ya no se usa
extranjerismo|Palabra tomada de otro idioma
sinónimo|Palabra de igual significado
antónimo|Palabra de significado opuesto
homónimo|Palabra que suena igual pero significa otra cosa
monosílabo|Palabra de una sola sílaba
esdrújula|Palabra acentuada en la antepenúltima sílaba
aguda|Palabra acentuada en la última sílaba
grave|Palabra acentuada en la penúltima sílaba
diminutivo|Forma que indica pequeñez
aumentativo|Forma que indica gran tamaño
gentilicio|Palabra que indica el lugar de origen
acrónimo|Sigla que se lee como palabra
## refranes
@Completá el refrán: «{k}…»||2
Obras son amores|que no buenas razones
Más vale prevenir|que curar
Ver para|creer
Poco a poco|se va lejos
El tiempo|es oro
Haz el bien|sin mirar a quién
Agua pasada|no mueve molino
El pez grande|se come al chico
Mal que por bien|no venga
Piensa mal|y acertarás
Cada uno|en su casa y Dios en la de todos
A quien Dios se la da|San Pedro se la bendice
Ande yo caliente|y ríase la gente
Al que no quiere caldo|taza y media
Cuando el gato no está|los ratones bailan
Del plato a la boca|se cae la sopa
Dame pan y dime tonto
El que la sigue|la consigue
El que tiene boca|se equivoca
Hecha la ley|hecha la trampa
La ocasión|hace al ladrón
Lo barato|sale caro
Lo cortés|no quita lo valiente
Más vale malo conocido|que bueno por conocer
Nadie es profeta|en su tierra
No hay dos|sin tres
No hay rosa|sin espinas
No todo lo que brilla|es oro
Perro viejo|no aprende trucos nuevos
Sobre gustos|no hay nada escrito
Todo tiene su tiempo
Una mano|lava la otra
Ojos que no ven|corazón que no siente
Al que nace para martillo|del cielo le caen los clavos
En río revuelto|ganancia de pescadores
De noche|todos los gatos son pardos
## animales
@¿Qué animal es {k}?||2
el felino más grande del mundo|El tigre
el ave nacional de Estados Unidos|El águila calva
el mamífero que pone huevos y tiene pico de pato|El ornitorrinco
el pez más grande del mundo|El tiburón ballena
el reptil más grande del mundo|El cocodrilo de agua salada
el primate más grande|El gorila
el roedor más grande|El carpincho
el ciervo más grande|El alce
el animal con el cuello más largo|La jirafa
el único mamífero que vuela de verdad|El murciélago
el ave que vuela hacia atrás|El colibrí
el animal que cambia de color para comunicarse y camuflarse, con lengua larga|El camaleón
el marsupial que duerme casi todo el día comiendo eucalipto|El koala
el animal símbolo de la WWF|El oso panda
el felino con manchas en forma de roseta de América|El yaguareté
el felino más veloz|El guepardo
el perro salvaje de Australia|El dingo
el ave que puede imitar la voz humana|El loro
el insecto que fabrica cera|La abeja
el pez que infla su cuerpo|El pez globo
el molusco con caparazón en espiral y tentáculos|El nautilo
el crustáceo que vive en conchas ajenas|El cangrejo ermitaño
el animal que tiene la lengua más larga respecto de su cuerpo|El camaleón
el animal más ruidoso del mundo|El cachalote
el ave de mayor envergadura|El albatros viajero
el pájaro que construye su nido de barro en forma de horno|El hornero
el ave rapaz más grande de los Andes|El cóndor andino
el pequeño mamífero que se enrolla y tiene púas, de Europa|El erizo
el mamífero acuático de Sudamérica con dientes enormes, llamado "lobo de río"|La nutria gigante
@¿Cuál es el nombre científico de {k}?|¿Qué animal es {v}?|3
el ser humano|Homo sapiens
el perro|Canis lupus familiaris
el gato|Felis catus
el león|Panthera leo
el tigre|Panthera tigris
el yaguareté|Panthera onca
el lobo|Canis lupus
el caballo|Equus caballus
la vaca|Bos taurus
el carpincho|Hydrochoerus hydrochaeris
el tiranosaurio|Tyrannosaurus rex
la mosca de la fruta|Drosophila melanogaster
@¿Cuánto vive aproximadamente {k}?||3
una tortuga gigante de Galápagos|Más de 100 años
un perro mediano|Entre 10 y 15 años
un gato doméstico|Entre 12 y 18 años
un elefante|Unos 60 o 70 años
una mosca común|Unas pocas semanas
un hámster|Dos o tres años
un caballo|Entre 25 y 30 años
una ballena de Groenlandia|Más de 200 años
## cuerpo
@¿Qué enfermedad o problema afecta principalmente {k}?||2
el asma|A las vías respiratorias
la diabetes|A la regulación del azúcar en sangre
la hepatitis|Al hígado
la gastritis|Al estómago
la conjuntivitis|A los ojos
la otitis|Al oído
la artritis|A las articulaciones
la meningitis|A las membranas del cerebro
la caries|A los dientes
el glaucoma|Al nervio óptico por la presión del ojo
las cataratas (en medicina)|Al cristalino del ojo
la anemia|A los glóbulos rojos
la osteoporosis|A los huesos
la apendicitis|Al apéndice
la neumonía|A los pulmones
la gingivitis|A las encías
la dermatitis|A la piel
la cistitis|A la vejiga
la sinusitis|A los senos paranasales
la amigdalitis|A las amígdalas
el alzhéimer|A la memoria y el cerebro
el párkinson|Al movimiento, por el sistema nervioso
la miopía|A la visión de lejos
la hipermetropía|A la visión de cerca
@¿Qué vitamina o mineral se asocia con {k}?||3
el escorbuto por su falta|Vitamina C
el raquitismo por su falta|Vitamina D
la coagulación de la sangre|Vitamina K
la visión nocturna|Vitamina A
la anemia por su falta|Hierro
el bocio por su falta|Yodo
los huesos y dientes|Calcio
los calambres por su falta|Magnesio y potasio
## espectaculos
@¿Quién compuso el ballet {k}?||3
El lago de los cisnes (ballet)|Chaikovski
La bella durmiente (ballet)|Chaikovski
Giselle|Adolphe Adam
Coppélia|Léo Delibes
La consagración de la primavera (ballet)|Stravinski
Romeo y Julieta (ballet)|Prokófiev
Don Quijote (ballet)|Ludwig Minkus
Estancia (ballet)|Alberto Ginastera
El sombrero de tres picos|Manuel de Falla
Bolero (ballet de Ida Rubinstein)|Maurice Ravel
@¿De qué país es el circo o la compañía {k}?||3
Cirque du Soleil|Canadá
Circo del Sol (en español)|Canadá
Ballet Bolshói|Rusia
Ballet Mariinski|Rusia
Royal Ballet|Reino Unido
Ballet de la Ópera de París|Francia
Ballet del Teatro Colón|Argentina
American Ballet Theatre|Estados Unidos
Fuerza Bruta|Argentina
Les Luthiers|Argentina
Tango Feroz (película)|Argentina
@¿Qué es {k}?||2
Les Luthiers|Un grupo argentino de humor musical con instrumentos propios
Fuerza Bruta|Un espectáculo argentino de acrobacias y efectos
La Bomba de Tiempo|Un grupo argentino de percusión improvisada
Midachi|Un trío argentino de humor
Los Pericos|Una banda argentina de reggae
Calle Corrientes|La avenida porteña de los teatros
el Paseo La Plaza|Un complejo de teatros en la calle Corrientes
el Gran Rex|Un gran teatro porteño de recitales
el Luna Park|Un estadio porteño de boxeo y recitales
el Movistar Arena|Un estadio cubierto porteño para recitales
Cosquín Rock|Un festival de rock en Córdoba
Lollapalooza Argentina|Un festival de música en San Isidro
el Festival de Cine de Mar del Plata|El único festival de cine clase A de Latinoamérica
el BAFICI|Un festival de cine independiente porteño
la Noche de los Museos|Una noche con museos abiertos y gratis en Buenos Aires
## futbol
@¿Qué apodo tiene {k}?|¿Qué jugador argentino tiene el apodo «{v}»?|2
Lionel Messi|La Pulga|1
Diego Maradona|El Diez o Pelusa|1
Gabriel Batistuta|Batigol|1
Sergio Agüero|El Kun|1
Ángel Di María|Fideo|1
Carlos Tevez|El Apache|1
Juan Sebastián Verón|La Brujita|2
Pablo Aimar|El Payaso|2
Ariel Ortega|El Burrito|2
Javier Mascherano|El Jefecito|2
Martín Palermo|El Titán|2
Hernán Crespo|Valdanito|3
Claudio Caniggia|El Pájaro|2
Javier Zanetti|Pupi|2
Gonzalo Higuaín|El Pipita|2
Lautaro Martínez|El Toro|2
Julián Álvarez|La Araña|2
Emiliano Martínez|Dibu|1
Rodrigo De Paul|Motorcito|2
Alexis Mac Allister|Colorado|3
Nicolás Otamendi|General|3
Ubaldo Fillol|El Pato|2
Hugo Gatti|El Loco|2
Mario Kempes|El Matador|2
Daniel Passarella|El Kaiser|2
Ricardo Bochini|El Bocha|2
Norberto Alonso|El Beto|3
Enzo Francescoli|El Príncipe|2
Marcelo Gallardo|El Muñeco|2
Ramón Díaz|El Pelado|3
Carlos Bianchi|El Virrey|2
Martín Demichelis|Micho|3
Guillermo Barros Schelotto|El Mellizo|2
Oscar Ruggeri|El Cabezón|2
@¿En qué club europeo brilló {k}?||2
Diego Maradona (1984-1991)|Napoli
Lionel Messi (2004-2021)|Barcelona
Alfredo Di Stéfano|Real Madrid
Gabriel Batistuta (1991-2000)|Fiorentina
Javier Zanetti|Inter de Milán
Sergio Agüero (2011-2021)|Manchester City
Carlos Tevez (2013-2015)|Juventus
Ángel Di María (2015-2022)|París Saint-Germain
Hernán Crespo (1996-2000)|Parma
Diego Simeone (como entrenador)|Atlético de Madrid
Mario Kempes (1976-1981)|Valencia
Javier Mascherano (2010-2018)|Barcelona
Gonzalo Higuaín (2016-2020)|Juventus
Pablo Aimar (2000-2006)|Valencia
Juan Sebastián Verón (1999-2001)|Lazio
Emiliano Martínez|Aston Villa
Lautaro Martínez|Inter de Milán
Julián Álvarez (2024-)|Atlético de Madrid
Enzo Fernández|Chelsea
@¿Quién ganó la Copa Libertadores {k}?||3
1964|Independiente
1967|Racing Club
1968|Estudiantes de La Plata
1972|Independiente
1977|Boca Juniors
1978|Boca Juniors
1985|Argentinos Juniors
1986|River Plate
1994|Vélez Sarsfield
1996|River Plate
2000|Boca Juniors
2003|Boca Juniors
2007|Boca Juniors
2009|Estudiantes de La Plata
2014|San Lorenzo
2015|River Plate
2018|River Plate
1984|Independiente
## autos
@¿Qué significa {k} en un auto?||3
el airbag|Una bolsa de aire que se infla en un choque
el ESP o control de estabilidad|Un sistema que corrige derrapes
la caja automática|Una caja que cambia las marchas sola
la tracción delantera|Que el motor mueve las ruedas de adelante
la dirección asistida|Una ayuda para girar el volante con poco esfuerzo
el cambio de aceite|Reemplazar el lubricante del motor
la alineación y balanceo|Ajustar ruedas para que vayan derechas y sin vibrar
el cardán|El eje que transmite la fuerza a las ruedas traseras
el diferencial|Permite que las ruedas giren a distinta velocidad en las curvas
el burro de arranque|El motor eléctrico que arranca el motor
la correa de distribución|Sincroniza el giro del cigüeñal y las válvulas
el cigüeñal|Convierte el movimiento de los pistones en giro
el carburador|Mezclaba aire y nafta en motores antiguos
la inyección electrónica|Dosifica el combustible con una computadora
el intercooler|Enfría el aire que sale del turbo
el silenciador|Reduce el ruido del escape
@¿Qué significa la señal de tránsito {k}?||2
un octógono rojo con la palabra PARE|Detenerse por completo
un triángulo invertido con borde rojo|Ceda el paso
un círculo rojo con una E tachada|Prohibido estacionar
un círculo con un número dentro|Velocidad máxima permitida
un triángulo con una persona caminando|Peligro: cruce de peatones
un cartel azul con una H|Hospital cercano
un cartel azul con una P|Estacionamiento permitido
una flecha curva tachada en un círculo|Prohibido girar
un triángulo con dos flechas opuestas|Doble mano, circulación en ambos sentidos
un círculo rojo con una bocina tachada|Prohibido usar la bocina
un cartel con un tren o barrera|Cruce ferroviario
un triángulo con piedras cayendo|Zona de derrumbes
## inventos
@¿En qué año, aproximadamente, se inventó {k}?||3
la imprenta de Gutenberg|1450
el teléfono de Bell|1876
la lámpara incandescente de Edison|1879
el avión de los Wright|1903
la radio de Marconi|1895
la televisión electrónica|1927
la penicilina|1928
el transistor|1947
el láser|1960
la World Wide Web|1989
el bolígrafo de Biro|1938
el automóvil de Benz|1886
la máquina de vapor de Watt|1769
el telégrafo de Morse|1837
el cinematógrafo|1895
la dinamita|1867
el pararrayos|1752
el microondas|1945
el primer celular portátil|1973
la vacuna de Jenner|1796
el código QR|1994
el colectivo porteño|1928
la máquina de escribir práctica|1868
el fonógrafo|1877
## naturaleza
@¿En qué región o ambiente vive naturalmente {k}?||2
el pingüino de Magallanes|Costas patagónicas
el yacaré overo|Esteros y bañados del litoral
el cóndor andino|Cordillera de los Andes
el huemul|Bosques andino-patagónicos
el tucán grande|Selva paranaense y yungas
el guanaco|Estepa patagónica y montaña
la vicuña|La Puna
el aguará guazú|Pastizales y esteros del norte
la ballena franca austral|Golfo Nuevo y Península Valdés
el flamenco austral|Lagunas salinas
el carpincho|Bañados y orillas de ríos
el tatú carreta|Chaco seco
la mara|Monte y estepa del centro y sur
el pudú|Bosques húmedos andinos
el lobo marino de un pelo|Costas del Atlántico sur
el puma|Casi todo el país
el ñandú|Pastizales y estepas
el oso hormiguero|Chaco y norte húmedo
el ciervo de los pantanos|Delta del Paraná e Iberá
la vizcacha|Pampa y monte
@¿Qué tipo de fenómeno es {k}?||2
un tsunami|Una ola gigante por un sismo submarino
un tornado|Un remolino de viento violento
un huracán|Una tormenta tropical enorme con vientos fuertes
una avalancha|Una gran masa de nieve que cae por una ladera
un alud de barro|Un deslizamiento de tierra y agua
una sequía|Un período largo sin lluvias
una inundación|El desborde del agua sobre tierras secas
un terremoto|Un movimiento brusco de la corteza terrestre
una erupción|La salida de lava, gases y cenizas de un volcán
una granizada|Una caída de granizo
una ola de calor|Varios días seguidos de temperaturas muy altas
una tormenta de arena|Viento que levanta grandes cantidades de arena
un eclipse|Un astro tapa la luz de otro
una aurora austral|Luces en el cielo cerca del polo sur
un arcoíris|La luz del sol se descompone en gotas de agua
@¿Qué capa o parte de la Tierra es {k}?||3
la corteza|La capa sólida exterior
el manto|La capa entre la corteza y el núcleo
el núcleo externo|La capa líquida de hierro y níquel
el núcleo interno|La esfera sólida central
la litosfera|La corteza y la parte rígida del manto superior
la hidrosfera|El conjunto de las aguas del planeta
la atmósfera|La capa de gases que rodea la Tierra
la biosfera|La zona donde hay vida
la troposfera|La capa baja de la atmósfera donde ocurre el clima
la estratosfera|La capa donde está la capa de ozono
## provincias
@¿En qué provincia se celebra {k}?|¿Qué fiesta se celebra en {v}?|2
la Fiesta Nacional de la Vendimia|Mendoza|1
el Festival Nacional de Folclore de Cosquín|Córdoba|1
la Fiesta Nacional del Sol|San Juan|2
la Fiesta Nacional del Poncho|Catamarca|2
el Carnaval del País en Gualeguaychú|Entre Ríos|1
la Fiesta Nacional del Chamamé|Corrientes|2
la Fiesta Nacional del Inmigrante|Misiones|2
la Fiesta Nacional de la Nieve|Río Negro|2
la Fiesta Nacional de la Cerveza (Villa General Belgrano)|Córdoba|2
la Fiesta Nacional de la Manzana|Río Negro|2
la Fiesta Nacional del Mar|Buenos Aires|2
el Carnaval de Humahuaca|Jujuy|2
la Fiesta Nacional del Limón|Tucumán|3
la Fiesta Nacional de la Chaya|La Rioja|2
la Fiesta Nacional de la Doma y Folclore de Jesús María|Córdoba|2
la Fiesta Nacional del Petróleo|Chubut|3
la Fiesta Nacional del Algodón|Chaco|3
la Fiesta Nacional del Pomelo|Formosa|3
la Fiesta de la Tradición de San Antonio de Areco|Buenos Aires|2
@¿Qué produce principalmente {k} entre sus economías regionales?||3
Mendoza|Vino
Tucumán|Limón y caña de azúcar
Misiones|Yerba mate y té
Río Negro|Manzanas y peras
Chaco|Algodón
Chubut|Lana y pesca
Corrientes|Arroz y cítricos
Entre Ríos|Aves y huevos
Santa Fe|Soja y lácteos
Buenos Aires|Granos y ganado vacuno
Neuquén|Petróleo y gas (Vaca Muerta)
San Juan|Uvas y minería
Catamarca|Nueces
Formosa|Ganado y pomelos
Tierra del Fuego|Electrónica y turismo
La Rioja|Olivos
## mitologia
@¿De qué mitología es {k}?|¿Cuál de estos personajes pertenece a la mitología {v}?|2
Zeus|griega|1
Odín|nórdica|1
Ra|egipcia|1
Quetzalcóatl|azteca|2
Inti|inca|2
Kukulkán|maya|2
Shiva|hindú|2
Amaterasu|japonesa|3
Anubis|egipcia|1
Thor|nórdica|1
Júpiter|romana|1
Jano|romana|3
Cernunnos|celta|3
Viracocha|inca|3
Tláloc|azteca|2
Itzamná|maya|3
Ganesha|hindú|2
Loki|nórdica|1
Isis|egipcia|2
Apolo|griega|1
Gilgamesh|mesopotámica|3
Marduk|mesopotámica|3
Ngenechén|mapuche|3
Tupá|guaraní|3
Susanoo|japonesa|3
Brigid|celta|3
## espacio
@¿Quién fue {k}?||2
Yuri Gagarin|El primer ser humano en el espacio
Valentina Tereshkova|La primera mujer en el espacio
Neil Armstrong|El primero en pisar la Luna
Buzz Aldrin|El segundo hombre en pisar la Luna
Alekséi Leónov|El primero en hacer una caminata espacial
Laika|La perra que fue el primer animal en orbitar la Tierra
Sally Ride|La primera astronauta estadounidense
Galileo Galilei|Quien observó las lunas de Júpiter con telescopio
Nicolás Copérnico|Quien propuso que la Tierra gira alrededor del Sol
Johannes Kepler|Quien descubrió que las órbitas son elipses
Edwin Hubble|Quien mostró que el universo se expande
Carl Sagan|El divulgador de la serie Cosmos
Stephen Hawking|El físico de los agujeros negros en silla de ruedas
Clyde Tombaugh|Quien descubrió Plutón
William Herschel|Quien descubrió Urano
Edmond Halley|Quien predijo el regreso de un cometa
Tycho Brahe|Astrónomo danés de observaciones precisas sin telescopio
Ptolomeo|Quien propuso el modelo geocéntrico
Franco Malerba|El primer astronauta italiano
Christa McAuliffe|La maestra que murió en el Challenger
@¿Cuánto dura un año (una vuelta al Sol) en {k}?||3
Mercurio|88 días terrestres
Venus|225 días terrestres
la Tierra|365 días
Marte|687 días terrestres
Júpiter|Casi 12 años terrestres
Saturno|Unos 29 años terrestres
Urano|Unos 84 años terrestres
Neptuno|Unos 165 años terrestres
## tecnologia
@¿Quién fundó o cofundó {k}?|¿Qué empresa fundó o cofundó {v}?|2
Microsoft|Bill Gates|1
Apple|Steve Jobs|1
Amazon|Jeff Bezos|1
Facebook|Mark Zuckerberg|1
Google|Larry Page|2
Tesla (como gran impulsor)|Elon Musk|1
SpaceX|Elon Musk|2
Mercado Libre|Marcos Galperin|2
Globant|Martín Migoya|3
Despegar|Roberto Souviron|3
Alibaba|Jack Ma|2
Twitter|Jack Dorsey|2
WhatsApp|Jan Koum|3
Netflix|Reed Hastings|3
Oracle|Larry Ellison|3
Nvidia|Jensen Huang|2
Spotify|Daniel Ek|3
Wikipedia|Jimmy Wales|2
Instagram|Kevin Systrom|3
@¿Qué es {k} en informática?||2
la memoria caché|Una memoria muy rápida y pequeña para datos frecuentes
un bit|La unidad mínima de información: un 0 o un 1
un byte|Un grupo de 8 bits
un píxel|El punto mínimo de una imagen digital
la resolución|La cantidad de píxeles de una pantalla
el ancho de banda|La cantidad de datos que pasan por segundo
la latencia|La demora en la respuesta de una conexión
un backup|Una copia de seguridad
el phishing|Un engaño para robar datos haciéndose pasar por otro
el ransomware|Un programa que secuestra archivos y pide rescate
un troyano|Un programa malicioso disfrazado de legítimo
una cookie|Un dato que guarda un sitio web en el navegador
el código fuente|Las instrucciones escritas por los programadores
la nube|Servicios y datos en servidores de internet
un bug|Un error en un programa
un píxel muerto|Un punto de la pantalla que no se enciende
el modo avión|Apaga las conexiones inalámbricas del teléfono
un captcha|Una prueba para saber si sos humano
la autenticación en dos pasos|Pedir un segundo código además de la contraseña
el streaming|Ver o escuchar contenido sin descargarlo completo
## comida
@¿Qué tipo de pasta es {k}?||3
el spaghetti|Pasta larga y fina de sección redonda
los tallarines|Pasta larga en cintas
los penne|Tubos cortados en diagonal
los fusilli|Espirales
los farfalle|Moños
los ravioles|Cuadrados rellenos
los sorrentinos|Pasta redonda rellena, creada en Mar del Plata
los capelettis|Rellenos en forma de sombrerito
los ñoquis|Bolitas de papa y harina
los canelones|Tubos o láminas enrolladas rellenas
la lasaña|Láminas en capas
los rigatoni|Tubos anchos con estrías
@¿Qué corte o achura es {k}?||3
el vacío|Un corte del flanco de la vaca
la entraña|El músculo del diafragma
el matambre|La capa entre el cuero y las costillas
el asado de tira|Costillas cortadas en tiras
la colita de cuadril|Un corte triangular del cuarto trasero
el ojo de bife|El centro del bife ancho
la molleja|El timo o glándula de la vaca
los chinchulines|El intestino delgado
la tira de riñón|Riñones de vaca
el bife de chorizo|Un corte del lomo bajo
la morcilla|Embutido de sangre
el chorizo|Embutido de carne picada de cerdo y vaca
## deportes
@¿En qué deporte se usa {k}?||2
el tie-break|Tenis
el hat-trick|Fútbol
el knock-out|Boxeo
el try|Rugby
el scrum|Rugby
el birdie|Golf
el slam dunk o volcada|Básquet
el chukker|Polo
el córner|Fútbol
el doble paso|Básquet
el jaque|Ajedrez
el ippon|Judo
el remate o "spike"|Vóley
el penal córner|Hockey sobre césped
la volea|Tenis
el pit stop|Automovilismo
la pole position|Automovilismo
el maillot amarillo|Ciclismo
el swing|Golf
el strike|Bowling
el touchdown|Fútbol americano
el fuera de juego (offside)|Fútbol
@¿De qué país es el deporte nacional {k}?||3
el pato|Argentina
el sumo|Japón
la pelota vasca|España (País Vasco)
el hurling|Irlanda
el taekwondo|Corea del Sur
el muay thai|Tailandia
la capoeira|Brasil
el hockey sobre hielo|Canadá
## cine
@¿Qué actor o actriz protagonizó «{k}»?|¿En cuál de estas películas actuó {v}?|2
El secreto de sus ojos|Ricardo Darín|1|arg
Nueve reinas|Ricardo Darín|2|arg
Relatos salvajes (episodio Bombita)|Ricardo Darín|2|arg
Argentina, 1985|Ricardo Darín|1|arg
El clan|Guillermo Francella|1|arg
Mi obra maestra|Guillermo Francella|2|arg
Esperando la carroza|Antonio Gasalla|2|arg
La historia oficial|Norma Aleandro|2|arg
Camila|Susú Pecoraro|3|arg
Tango feroz|Fernán Mirás|3|arg
Un lugar en el mundo|Federico Luppi|3|arg
El ciudadano ilustre|Oscar Martínez|2|arg
Esperando al mesías|Daniel Hendler|3|arg
Titanic|Leonardo DiCaprio|1|int
El lobo de Wall Street|Leonardo DiCaprio|1|int
Forrest Gump|Tom Hanks|1|int
Náufrago|Tom Hanks|1|int
Rocky|Sylvester Stallone|1|int
Terminator|Arnold Schwarzenegger|1|int
Indiana Jones|Harrison Ford|1|int
Piratas del Caribe|Johnny Depp|1|int
Taxi Driver|Robert De Niro|2|int
Toro salvaje|Robert De Niro|3|int
Pulp Fiction|John Travolta|2|int
Gladiador|Russell Crowe|2|int
Mujer bonita|Julia Roberts|2|int
Desayuno en Tiffany's|Audrey Hepburn|2|int
Casablanca|Humphrey Bogart|2|int
Mary Poppins|Julie Andrews|2|int
El silencio de los inocentes|Anthony Hopkins|2|int
Matrix|Keanu Reeves|1|int
Joker|Joaquin Phoenix|1|int
Oppenheimer|Cillian Murphy|2|int
La La Land|Emma Stone|2|int
Barbie|Margot Robbie|1|int
El diablo viste a la moda|Meryl Streep|2|int
Tiempos modernos|Charles Chaplin|1|int
Misión imposible|Tom Cruise|1|int
Top Gun|Tom Cruise|1|int
El Gran Lebowski|Jeff Bridges|3|int
Perfume de mujer|Al Pacino|2|int
Cara cortada|Al Pacino|2|int
@¿Qué personaje es el villano de {k}?||2
Harry Potter|Lord Voldemort
La guerra de las galaxias (trilogía original)|Darth Vader
El rey león|Scar
La sirenita|Úrsula
Blancanieves|La reina malvada
Aladdín|Jafar
101 dálmatas|Cruella de Vil
Peter Pan|El capitán Garfio
La bella durmiente|Maléfica
Batman|El Guasón
Superman|Lex Luthor
Spider-Man|El Duende Verde
Toy Story 2|Zurg
El señor de los anillos|Sauron
El mago de Oz|La bruja malvada del oeste
Los Vengadores: Infinity War|Thanos
## arte
@¿Qué escultor hizo «{k}»?|¿Cuál de estas esculturas hizo {v}?|3
El David (mármol, Florencia)|Miguel Ángel
La Piedad del Vaticano|Miguel Ángel
El pensador|Auguste Rodin
El beso (escultura)|Auguste Rodin
El éxtasis de santa Teresa|Gian Lorenzo Bernini
Apolo y Dafne|Gian Lorenzo Bernini
El David de bronce (Florencia)|Donatello
Hombre que camina|Alberto Giacometti
Mamá (araña gigante)|Louise Bourgeois
La Floralis Genérica|Eduardo Catalano
Las Nereidas (fuente de Buenos Aires)|Lola Mora
El Cristo Redentor de Río|Paul Landowski
Balloon Dog|Jeff Koons
@¿En qué ciudad está el museo {k}?|¿Qué museo está en {v}?|2
del Louvre|París|1
de Orsay|París|2
del Prado|Madrid|1
Reina Sofía|Madrid|2
Thyssen-Bornemisza|Madrid|3
Británico|Londres|1
Tate Modern|Londres|2
Metropolitano (Met)|Nueva York|2
MoMA|Nueva York|2
Guggenheim|Bilbao|2
Uffizi|Florencia|2
Vaticanos|Ciudad del Vaticano|2
Hermitage|San Petersburgo|2
Rijksmuseum|Ámsterdam|2
Van Gogh|Ámsterdam|2
Egipcio|El Cairo|2
Nacional de Antropología|Ciudad de México|2
Frida Kahlo (Casa Azul)|Ciudad de México|2
MALBA|Buenos Aires|1
Nacional de Bellas Artes|Buenos Aires|1
de La Plata (ciencias naturales)|La Plata|2
Evita|Buenos Aires|2
Casa de Ricardo Rojas|Buenos Aires|3
Emilio Caraffa|Córdoba|3
Castagnino|Rosario|3
Quinquela Martín|Buenos Aires|2
## historietas
@¿Cómo se llama {k}?||2
el perro de Mickey|Pluto
la novia de Popeye|Olivia
el perro de Garfield|Odie
la mascota de Charlie Brown|Snoopy
el perro de Tintín|Milú
el dinosaurio de los Picapiedra|Dino
la hija de Pedro Picapiedra|Pebbles
el mejor amigo de Bob Esponja|Patricio
el caracol de Bob Esponja|Gary
el perro de los Simpson|Ayudante de Santa
el gato de los Simpson|Bola de Nieve
el sobrino de Patoruzú|Patoruzito
el caballo de Patoruzú|Pampero
el perro de Inodoro Pereyra|Mendieta
la mujer de Inodoro Pereyra|Eulogia
el caballo del Llanero Solitario|Plata
el burro de Shrek|Burro
## curiosos
@¿A qué le tiene miedo una persona con {k}?|¿Cómo se llama el miedo a {v}?|3
aracnofobia|Las arañas
claustrofobia|Los lugares cerrados
agorafobia|Los espacios abiertos o multitudes
acrofobia|Las alturas
hidrofobia|El agua
nictofobia|La oscuridad
aerofobia|Volar en avión
cinofobia|Los perros
ailurofobia|Los gatos
ofidiofobia|Las serpientes
hematofobia|La sangre
tripanofobia|Las agujas e inyecciones
glosofobia|Hablar en público
xenofobia|Los extranjeros
coulrofobia|Los payasos
triscaidecafobia|El número 13
astrafobia|Los truenos y relámpagos
ornitofobia|Las aves
entomofobia|Los insectos
odontofobia|El dentista
nomofobia|Quedarse sin celular
emetofobia|Vomitar
tanatofobia|La muerte
pirofobia|El fuego
talasofobia|El mar profundo
ablutofobia|Bañarse
cronofobia|El paso del tiempo
@¿Qué colecciona un {k}?|¿Cómo se llama quien colecciona {v}?|3
filatelista|Sellos postales
numismático|Monedas y billetes
bibliófilo|Libros
tegestólogo|Posavasos
vexilólogo (estudioso)|Banderas
lepidopterólogo (estudioso)|Mariposas
orquidófilo|Orquídeas
@¿Cuántos {k}?||2
lados tiene un hexágono|6
lados tiene un heptágono|7
lados tiene un decágono|10
lados tiene un dodecágono|12
caras tiene un cubo|6
caras tiene un tetraedro|4
caras tiene un dodecaedro|12
caras tiene un icosaedro|20
jugadores hay en un equipo de hándbol en cancha|7
años dura un mandato presidencial argentino|4
años tiene una olimpiada (período entre Juegos)|4
días tiene febrero en un año bisiesto|29
semanas tiene un año, aproximadamente|52
estrellas tiene la bandera de la Unión Europea|12
estrellas tiene la bandera de Estados Unidos|50
anillos tiene la bandera olímpica|5
colores tiene el arcoíris tradicional|7
patas tiene un cangrejo, contando las pinzas|10
cromosomas tiene una célula humana|46
huesos tiene el cráneo humano|22
dientes de leche tiene un niño|20
cámaras tiene el estómago de una vaca|4
corazones tiene un pulpo|3
ojos tiene una araña común|8
alas tiene una abeja|4
cuerdas tiene un charango|10
teclas tiene un piano|88
casilleros tiene un tablero de damas|64
fichas tiene un juego de damas completo|24
fichas tiene el dominó doble seis|28
cartas tiene un mazo español completo con 8 y 9|48
@¿Cuál es {k}?||2
el metal más caro del mundo por gramo, de uso común|El rodio
el metal más liviano|El litio
el metal con el punto de fusión más alto|El wolframio
el metal líquido a temperatura ambiente usado en termómetros antiguos|El mercurio
el gas más liviano|El hidrógeno
el gas noble más común en el aire|El argón
el material natural más duro|El diamante
el hueso más largo del cuerpo|El fémur
el músculo más fuerte por su tamaño|El masetero
el sentido que primero se desarrolla en un bebé|El tacto
la serpiente más venenosa de tierra|La taipán del interior
el insecto más rápido en vuelo|La libélula
el animal más longevo conocido|La almeja de Islandia
el pájaro más chico|El colibrí abeja
el idioma más hablado del mundo sumando nativos y no nativos|El inglés
el alfabeto con más letras según los récords|El jemer
el país con más idiomas hablados|Papúa Nueva Guinea
el río que cruza más países|El Danubio
la ciudad más alta del mundo con más de 100.000 habitantes|El Alto
la capital más austral del mundo|Wellington
el lugar más lluvioso del mundo|Mawsynram (India)
el lugar más caluroso medido|El Valle de la Muerte
el estrecho más angosto entre continentes|El Bósforo
el país con más volcanes activos|Indonesia
el país con más premios Nobel|Estados Unidos
@¿Qué es {k}?||3
una palabra polisémica|Una palabra con varios significados
un acróstico|Un poema cuyas iniciales forman una palabra
un pangrama|Una frase que usa todas las letras del alfabeto
un lipograma|Un texto que evita una letra
un trabalenguas|Una frase difícil de pronunciar rápido
un caligrama|Un poema cuyas palabras forman un dibujo
un hápax|Una palabra que aparece una sola vez en un texto
una sinécdoque|Nombrar la parte por el todo
un retruécano|Repetir palabras invirtiendo su orden con otro sentido
la serendipia|Un hallazgo valioso por casualidad
el efecto mariposa|Un cambio pequeño que causa grandes efectos
la paradoja del cumpleaños|Con 23 personas hay más de 50 % de que dos cumplan el mismo día
el déjà vu|La sensación de haber vivido ya algo
la pareidolia|Ver caras o formas en cosas, como nubes
el efecto placebo|Mejorar por creer que se recibe un remedio
la ley de Murphy|Si algo puede salir mal, saldrá mal
la navaja de Ockham|La explicación más simple suele ser la mejor
el síndrome de Estocolmo|Simpatía de un rehén por su captor
el número de Dunbar|Cuántas relaciones estables puede tener una persona (unas 150)
el efecto Mandela|Un recuerdo falso compartido por mucha gente
## inventos
@¿De qué país era {k}, el inventor?||3
Thomas Edison|Estados Unidos
Alexander Graham Bell|Escocia
Guglielmo Marconi|Italia
Nikola Tesla|Imperio austrohúngaro (actual Croacia)
Alessandro Volta|Italia
Alfred Nobel|Suecia
Johannes Gutenberg|Alemania
Karl Benz|Alemania
Rudolf Diesel|Alemania
James Watt|Escocia
Samuel Morse|Estados Unidos
Louis Braille|Francia
Ladislao Biro|Hungría
Juan Vucetich|Croacia (entonces Austria-Hungría)
Isaac Peral|España
Juan de la Cierva|España
Blaise Pascal|Francia
Christiaan Huygens|Países Bajos
Evangelista Torricelli|Italia
Anders Celsius|Suecia
Daniel Fahrenheit|Polonia (Danzig)
John Logie Baird|Escocia
Tim Berners-Lee|Inglaterra
Masahiro Hara|Japón
@¿Qué invento se usó primero, {k}?||3
el papel o la imprenta|El papel
la rueda o la escritura|La rueda
la brújula o el telescopio|La brújula
el telégrafo o el teléfono|El telégrafo
la radio o la televisión|La radio
el avión o el helicóptero práctico|El avión
el fonógrafo o el disco compacto|El fonógrafo
el automóvil a nafta o la bicicleta con pedales|La bicicleta con pedales
el globo aerostático o el avión|El globo aerostático
la pila eléctrica o la lámpara incandescente|La pila eléctrica
el reloj de péndulo o el reloj pulsera|El reloj de péndulo
el microscopio o los rayos X|El microscopio
@¿Para qué sirve {k}?||2
un sextante|Para medir la altura de los astros y orientarse en el mar
un astrolabio|Para ubicar astros y saber la hora y la latitud
un periscopio|Para ver por encima de un obstáculo, como en un submarino
un sismógrafo|Para registrar terremotos
un estetoscopio|Para escuchar el corazón y los pulmones
un tensiómetro|Para medir la presión arterial
un desfibrilador|Para devolver el ritmo normal al corazón con una descarga
un marcapasos|Para regular los latidos del corazón
un pararrayos|Para desviar los rayos a tierra
una brújula|Para orientarse con el campo magnético
un caleidoscopio|Para ver figuras de colores con espejos
un metrónomo|Para marcar el tempo en música
un catalejo|Para ver objetos lejanos
un ábaco|Para hacer cuentas con cuentas que se deslizan
una clepsidra|Para medir el tiempo con agua
un reloj de arena|Para medir un tiempo fijo con arena
un velocímetro|Para indicar la velocidad
un termo|Para conservar la temperatura de un líquido
una olla a presión|Para cocinar más rápido con vapor a presión
un nivel de burbuja|Para comprobar que algo esté horizontal
## naturaleza
@¿Qué tipo de roca o mineral es {k}?||3
el granito|Una roca ígnea de grano grueso
el basalto|Una roca volcánica oscura
la piedra pómez|Una roca volcánica tan liviana que flota
la obsidiana|Un vidrio volcánico negro
el mármol|Una roca metamórfica que viene de la caliza
la pizarra|Una roca metamórfica que se separa en láminas
la caliza|Una roca sedimentaria de carbonato de calcio
la arenisca|Una roca sedimentaria de granos de arena
el cuarzo|Un mineral muy común y duro de sílice
la rodocrosita|La piedra nacional argentina, rosada
la mica|Un mineral que se separa en hojas finas
el talco|El mineral más blando de la escala de Mohs
el yeso|Un mineral blando usado en construcción
la turquesa|Un mineral azul verdoso usado en joyería
el carbón|Una roca formada por restos vegetales
@¿Qué parte de la planta es {k}?|¿Cómo se llama {v}?|2
la raíz|La parte que absorbe agua y sujeta la planta
el tallo|La parte que sostiene y lleva la savia
la hoja|La parte donde ocurre la mayor parte de la fotosíntesis
la flor|La parte que sirve para la reproducción
el fruto|La parte que protege las semillas
la semilla|La parte que da origen a una nueva planta
el pétalo|Cada pieza de color de la flor
el estambre|La parte masculina de la flor, con polen
el pistilo|La parte femenina de la flor
el polen|El polvo que fecunda las flores
la savia|El líquido que circula por la planta
la corteza|La capa externa del tronco
el estoma|Un poro de la hoja para el intercambio de gases
la clorofila|El pigmento verde que capta la luz
el bulbo|Un tallo subterráneo con reservas, como la cebolla
el tubérculo|Un tallo subterráneo engrosado, como la papa
@¿En qué época del año ocurre en Argentina {k}?||2
la floración de los jacarandás porteños|Primavera (noviembre)
la caída de las hojas de los plátanos|Otoño
la temporada de nieve en Bariloche|Invierno
la llegada de las ballenas a Península Valdés|Invierno y primavera
el pico de calor en el Chaco|Verano
las heladas en la pampa|Invierno
## espectaculos
@¿Qué instrumento o recurso se asocia con {k}?||3
un mimo|El silencio y los gestos
un ventrílocuo|Un muñeco que parece hablar
un malabarista|Pelotas, clavas o aros en el aire
un equilibrista|La cuerda floja
un faquir|La cama de clavos
un escapista|Cadenas y candados
un domador|Un látigo y una jaula, en el circo antiguo
un trapecista|Las barras colgantes y la red
un titiritero|Los títeres
un tragafuegos|Antorchas encendidas
un contorsionista|El cuerpo flexible que se dobla de formas imposibles
un mago de cartas|La baraja y el truco de manos
un clown|La nariz roja
un DJ|Las bandejas y la música mezclada
un stand-upero|El micrófono y el humor contado
@¿En qué ciudad nació el famoso festival o espectáculo {k}?||3
el Festival de Cannes|Cannes
la Berlinale|Berlín
el Festival de Venecia|Venecia
el Festival de Viña del Mar|Viña del Mar
el Festival de Cosquín|Cosquín
la Fiesta de la Vendimia|Mendoza
el Carnaval de Río|Río de Janeiro
el Oktoberfest|Múnich
Woodstock (1969)|Bethel, Nueva York
el Festival de Glastonbury|Pilton, Inglaterra
Rock al Parque|Bogotá
el Festival de Eurovisión (primera edición)|Lugano
el Festival de Sanremo|Sanremo
## autos
@¿A qué categoría o competencia pertenece {k}?||3
el Turismo Carretera|Automovilismo argentino de autos de producción modificados
el TC2000|Turismo argentino con autos de calle modernos
la Fórmula 1|Monoplazas del campeonato mundial
el Rally Dakar|Raid en desierto y montaña
el MotoGP|Motociclismo de velocidad mundial
las 24 Horas de Le Mans|Carrera de resistencia en Francia
la Indy 500|Carrera en óvalo en Estados Unidos
la NASCAR|Autos de turismo en óvalos de EE. UU.
el WRC|Campeonato Mundial de Rally
la Fórmula E|Monoplazas eléctricos
el Top Race|Categoría argentina de autos con carrocería de turismo
@¿Qué piloto ganó el campeonato de Fórmula 1 de {k}?||3
1951|Juan Manuel Fangio
1957|Juan Manuel Fangio
1988|Ayrton Senna
1994|Michael Schumacher
2005|Fernando Alonso
2007|Kimi Räikkönen
2008|Lewis Hamilton
2009|Jenson Button
2010|Sebastian Vettel
2016|Nico Rosberg
2021|Max Verstappen
1976|James Hunt
1985|Alain Prost
1992|Nigel Mansell
1981|Nelson Piquet
## provincias
@¿Qué apodo tiene la ciudad de {k}?||2
Mar del Plata|La Feliz
La Plata|La ciudad de las diagonales
Córdoba|La Docta
Rosario|La Chicago argentina
Salta|La Linda
San Miguel de Tucumán|El Jardín de la República
Santiago del Estero|La Madre de Ciudades
Mendoza|La tierra del sol y del buen vino
Ushuaia|El fin del mundo
Corrientes|La ciudad de las siete puntas
Bariloche|La capital del chocolate
Bahía Blanca|La puerta de la Patagonia
@¿Cuál es el punto más alto de la provincia de {k}?||3
Mendoza|El Aconcagua
Córdoba|El cerro Champaquí
Buenos Aires|El cerro Tres Picos
Neuquén|El volcán Domuyo
Tucumán|El cerro del Bolsón
Catamarca|El Ojos del Salado
## mitologia
@¿Qué hijo o descendiente tuvo {k} según el mito?||3
Zeus y Leto|Apolo y Artemisa
Zeus y Maya|Hermes
Zeus y Sémele|Dionisio
Zeus y Alcmena|Hércules
Zeus y Dánae|Perseo
Cronos y Rea|Zeus y sus hermanos olímpicos
Urano y Gea|Los titanes
Odín y Frigg|Balder
Osiris e Isis|Horus
Zeus y Hera|Ares
Poseidón y Medusa|Pegaso
Ares y Afrodita|Eros, en algunas versiones
@¿Qué símbolo o atributo identifica a {k}?|¿Qué dios o héroe se identifica con {v}?|2
Zeus|El rayo
Poseidón|El tridente
Hades|El casco de invisibilidad y el perro Cerbero
Atenea|La lechuza y la égida
Hermes|Las sandalias aladas y el caduceo
Apolo|La lira y el laurel
Artemisa|El arco y la cierva
Ares|La lanza y el yelmo
Afrodita|La paloma y la concha marina
Dionisio|La vid y el tirso
Hefesto|El martillo y el yunque
Deméter|La espiga de trigo
Hércules|La piel del león de Nemea y la maza
Thor|El martillo Mjolnir
Odín|Los dos cuervos y la lanza Gungnir
Anubis|La cabeza de chacal
Horus|El ojo y la cabeza de halcón
Cupido|El arco y las flechas del amor
Neptuno|El tridente romano y los caballos marinos
Jano|Las dos caras
@¿Qué hay en {k}?||3
el Olimpo|El hogar de los dioses griegos
el Tártaro|El abismo más profundo del inframundo griego
los Campos Elíseos|El paraíso de los héroes griegos
el Valhalla|El salón de Odín para los guerreros caídos
Asgard|El reino de los dioses nórdicos
Midgard|La tierra de los humanos en la mitología nórdica
Yggdrasil|El árbol que une los nueve mundos nórdicos
el río Estigia|El río que separa el mundo de los vivos y los muertos
el laberinto de Creta|El Minotauro
la Atlántida|Una isla legendaria hundida en el mar
Avalon|La isla legendaria del rey Arturo
El Dorado|Una ciudad legendaria de oro en América
el Mictlán|El inframundo azteca
el Hanan Pacha|El mundo de arriba para los incas
## espacio
@¿Qué es {k} y dónde está?||3
el monte Olimpo de Marte|El volcán más grande del sistema solar
el Valle Marineris|Un cañón gigantesco en Marte
la Gran Mancha Roja|Una tormenta gigante en Júpiter
la Gran Mancha Oscura|Una tormenta en Neptuno
el hexágono de Saturno|Una corriente de nubes con seis lados en el polo norte de Saturno
el mar de la Tranquilidad|La llanura lunar donde bajó el Apolo 11
Tombaugh Regio|La zona con forma de corazón en Plutón
la cara oculta de la Luna|El lado que nunca vemos desde la Tierra
los géiseres de Encélado|Chorros de agua helada de una luna de Saturno
los lagos de metano de Titán|Lagos de hidrocarburos en una luna de Saturno
el cráter Tycho|Un cráter brillante con rayos en la Luna
@¿De qué color se ve {k}?||2
Marte|Rojizo
Neptuno|Azul intenso
Urano|Celeste verdoso
Venus|Blanco amarillento brillante
Júpiter|Franjas marrones, blancas y anaranjadas
Saturno|Amarillo pálido
el Sol desde el espacio|Blanco
Betelgeuse|Rojo anaranjado
Rigel|Azul blanquecino
la Luna|Gris
## cuerpo
@¿Cuántos {k} tiene el cuerpo humano adulto, aproximadamente?||3
huesos|206
dientes definitivos|32
músculos|Más de 600
litros de sangre|5
vértebras|33
pares de costillas|12
pares de nervios craneales|12
pares de cromosomas|23
cámaras del corazón|4
pulmones|2
riñones|2
metros de intestino delgado|Unos 6
@¿Qué sentido se asocia con {k}?||2
la retina|La vista
la cóclea|El oído
las papilas gustativas|El gusto
el bulbo olfatorio|El olfato
los corpúsculos de la piel|El tacto
el oído interno vestibular|El equilibrio
el tímpano|El oído
el cristalino|La vista
@¿Qué hueso es conocido como {k}?||3
el más largo del cuerpo|El fémur
el más chico del cuerpo|El estribo
el que forma la mandíbula|El maxilar inferior
el del talón|El calcáneo
el de la rodilla|La rótula
el de la frente|El frontal
el de la nuca|El occipital
el que sostiene la lengua sin tocar otro hueso|El hioides
la última parte de la columna|El cóccix
## comida
@¿De qué fruta o planta se hace {k}?||2
el dulce de membrillo|Del membrillo
el aceite de oliva|De la aceituna
el café|Del grano de un cafeto
el té|De la hoja de la planta del té
el chocolate|Del cacao
la tapioca|De la mandioca
el azúcar común|De la caña o la remolacha
el vino|De la uva
la sidra|De la manzana
el tequila|Del agave azul
el maní tostado|De una legumbre que crece bajo tierra
la vainilla|Del fruto de una orquídea
la canela|De la corteza de un árbol
el arroz con leche|Del arroz
el pochoclo|Del maíz pisingallo
@¿Qué vitamina o nutriente abunda en {k}?||3
la naranja|Vitamina C
la zanahoria|Betacaroteno (vitamina A)
la leche|Calcio
las lentejas|Hierro
el pescado azul|Omega 3
la banana|Potasio
el pan integral|Fibra
la carne|Proteínas
el aceite de oliva|Grasas saludables
las espinacas|Hierro y vitamina K
el huevo|Proteínas de alta calidad
la sal yodada|Yodo
## tecnologia
@¿Qué hace la tecla o atajo {k}?||2
Ctrl + C|Copiar
Ctrl + V|Pegar
Ctrl + X|Cortar
Ctrl + Z|Deshacer
Ctrl + Y|Rehacer
Ctrl + S|Guardar
Ctrl + P|Imprimir
Ctrl + F|Buscar
Ctrl + A|Seleccionar todo
Alt + F4|Cerrar la ventana
Windows + L|Bloquear la computadora
Windows + D|Mostrar el escritorio
Alt + Tab|Cambiar de ventana
Ctrl + Shift + Esc|Abrir el Administrador de tareas
F5|Actualizar la página
Impr Pant|Capturar la pantalla
Ctrl + T|Abrir una pestaña nueva en el navegador
Ctrl + W|Cerrar la pestaña
## refranes
@¿Qué quiere decir el refrán «{k}»?|¿Qué refrán significa «{v}»?|3
Al que madruga, Dios lo ayuda|El esfuerzo temprano trae recompensa
Más vale pájaro en mano que cien volando|Mejor algo seguro que mucho incierto
No por mucho madrugar amanece más temprano|Apurarse no acelera lo que lleva su tiempo
En boca cerrada no entran moscas|A veces conviene callar
Perro que ladra no muerde|Quien amenaza mucho rara vez actúa
Ojos que no ven, corazón que no siente|Lo que no sabemos no nos duele
Camarón que se duerme se lo lleva la corriente|El que se descuida pierde oportunidades
Cría cuervos y te sacarán los ojos|Quien ayuda a malos puede salir perjudicado
Del dicho al hecho hay mucho trecho|Decir es fácil, hacer es lo difícil
Dime con quién andas y te diré quién eres|Las compañías muestran cómo es uno
El hábito no hace al monje|Las apariencias no definen a la persona
En casa de herrero, cuchillo de palo|Falta algo justo donde más debería haber
Más vale tarde que nunca|Es mejor hacer algo tarde que no hacerlo
No hay mal que dure cien años|Los problemas terminan pasando
Quien mucho abarca poco aprieta|El que quiere hacer todo no hace nada bien
A caballo regalado no se le miran los dientes|Lo regalado se acepta sin criticar
Agua que no has de beber, déjala correr|No te metas en lo que no te interesa
Cuando el río suena, agua trae|Si se rumorea algo, algo de cierto tiene
De tal palo, tal astilla|Los hijos se parecen a los padres
La curiosidad mató al gato|Meterse en todo puede traer problemas
Lo barato sale caro|Lo de mala calidad termina costando más
Mal de muchos, consuelo de tontos|Que otros sufran lo mismo no arregla nada
No hay que buscarle la quinta pata al gato|No hay que complicar lo simple
Ojo por ojo, diente por diente|Devolver el daño con el mismo daño
Quien ríe último ríe mejor|No hay que festejar antes de tiempo
Una golondrina no hace verano|Un solo caso no prueba una regla
A río revuelto, ganancia de pescadores|Del desorden sacan provecho los aprovechados
Cada loco con su tema|Cada uno tiene sus manías
Al mal tiempo, buena cara|Hay que tomar las dificultades con optimismo
El que no llora no mama|Hay que pedir para conseguir
Zapatero, a tus zapatos|Cada uno a lo que sabe hacer
No hay peor ciego que el que no quiere ver|Negar la evidencia es la peor ceguera
Tanto va el cántaro a la fuente que al final se rompe|Si se arriesga mucho, termina saliendo mal
Lo cortés no quita lo valiente|Ser amable no es ser débil
El que avisa no traiciona|Quien advierte antes no engaña
Del árbol caído todos hacen leña|Cuando alguien cae, todos se aprovechan
Muerto el perro, se acabó la rabia|Quitada la causa, se termina el problema
A falta de pan, buenas son tortas|Si no hay lo mejor, se acepta lo que hay
Nadie es profeta en su tierra|Cuesta ser valorado en el propio lugar
Las paredes oyen|Hay que cuidar lo que se dice
Sobre gustos no hay nada escrito|Cada uno tiene sus preferencias
Más vale prevenir que curar|Es mejor anticiparse a los problemas
Hecha la ley, hecha la trampa|Siempre hay quien busca evadir las normas
El tiempo es oro|No hay que perder el tiempo
## argentina
@¿Qué significa la expresión argentina «{k}»?|¿Qué expresión argentina significa «{v}»?|2
estar al horno|Estar en problemas
hacer la vista gorda|Fingir no ver algo
tirar la toalla|Rendirse
ponerse las pilas|Ponerse activo, esforzarse
ser un chanta|Ser un mentiroso o fanfarrón
hacer una vaquita|Juntar plata entre varios
pegar onda|Caerse bien, entenderse
tomar el pelo|Burlarse de alguien
hacerse el sota|Hacerse el desentendido
tirar la chancleta|Liberarse y divertirse sin culpas
ser un hueso duro de roer|Ser difícil de vencer o convencer
estar hecho pelota|Estar muy cansado o destruido
ser de madera|Ser muy torpe en algo
estar re manija|Estar muy entusiasmado o ansioso
hacer fiaca|No tener ganas de hacer nada
mandarse una macana|Cometer un error
tener mala leche|Tener mala intención o mala suerte
ser un capo|Ser muy bueno en algo
ponerse la camiseta|Comprometerse con algo
buscar la quinta pata al gato|Complicar lo simple
@¿Qué significa la palabra lunfarda «{k}»?|¿Cuál es la palabra lunfarda para «{v}»?|3
bondi|Colectivo
guita|Dinero
mango|Peso (moneda)
mina|Mujer
pibe|Chico
laburo|Trabajo
morfar|Comer
cana|Policía
bulín|Departamento o pieza
fiaca|Pereza
chamuyo|Charla para convencer
mufa|Mala suerte
quilombo|Lío, desorden
birra|Cerveza
trucho|Falso
groso|Muy bueno
bancar|Aguantar o apoyar
chabón|Tipo, muchacho
## historietas
@¿En qué ciudad vive {k}?||2
Batman|Ciudad Gótica
Superman|Metrópolis
Spider-Man|Nueva York
Los Simpson|Springfield
Los Picapiedra|Piedradura
Bob Esponja|Fondo de Bikini
Los Pitufos|La aldea de los Pitufos
Astérix|Una aldea gala de Armórica
Mafalda|Buenos Aires
Flash|Central City
@¿Qué poder tiene {k}?||2
Superman|Superfuerza, vuelo y visión de calor
Flash|Supervelocidad
Spider-Man|Trepar paredes y sentido arácnido
Hulk|Fuerza que crece con su enojo
el Hombre Invisible o la Mujer Invisible|Hacerse invisible
Aquaman|Respirar bajo el agua y hablar con los peces
Wolverine|Curarse rápido y garras de metal
Magneto|Controlar el metal con magnetismo
Tormenta (X-Men)|Controlar el clima
Ant-Man|Achicarse al tamaño de una hormiga
Linterna Verde|Crear objetos con la luz de su anillo
Iron Man|Una armadura tecnológica
la Mujer Maravilla|Fuerza divina y el lazo de la verdad
Thor|Controlar el trueno con su martillo
Doctor Strange|La magia
Súper Hijitus|Volar y superfuerza con su sombrero mágico
## palabras
@¿Cuál es el femenino de «{k}»?||2
actor|actriz
emperador|emperatriz
gallo|gallina
caballo|yegua
toro|vaca
carnero|oveja
yerno|nuera
padrino|madrina
rey|reina
príncipe|princesa
duque|duquesa
héroe|heroína
poeta|poetisa o poeta
alcalde|alcaldesa
barón|baronesa
zar|zarina
jabalí|jabalina
@¿Qué significa el prefijo «{k}» en palabras como las del ejemplo?|¿Qué prefijo significa «{v}»?|3
anti- (antivirus)|Contra
pre- (prehistoria)|Antes
post- (posguerra)|Después
sub- (submarino)|Debajo
super- (superhéroe)|Por encima, más
multi- (multicolor)|Muchos
mono- (monociclo)|Uno solo
bi- (bicicleta)|Dos
tri- (triángulo)|Tres
tele- (teléfono)|Lejos
auto- (autobiografía)|Por sí mismo
hiper- (hipermercado)|Exceso, muy grande
hipo- (hipotermia)|Por debajo, escaso
inter- (internacional)|Entre
extra- (extraterrestre)|Fuera de
re- (rehacer)|Otra vez
des- (deshacer)|Negación o inversión
micro- (microscopio)|Muy pequeño
macro- (macroeconomía)|Muy grande
poli- (polígono)|Varios
@¿Cómo se llama el sonido que hace {k}?||2
el perro|Ladrido
el gato|Maullido
el caballo|Relincho
la vaca|Mugido
la oveja|Balido
el cerdo|Gruñido
el león|Rugido
el burro|Rebuzno
la serpiente|Siseo
el pato|Graznido
el pájaro|Trino o gorjeo
la abeja|Zumbido
el lobo|Aullido
la rana|Croar
el gallo|Canto o quiquiriquí
el elefante|Barrito
el ciervo|Bramido
## animales
@¿Cómo se llama la hembra del {k}?||2
el caballo|Yegua
toro|Vaca
gallo|Gallina
carnero|Oveja
el león|Leona
tigre|Tigresa
el jabalí|Jabalina
el cerdo|Cerda o chancha
el perro|Perra
el ciervo|Cierva
el pato|Pata
@¿Qué animal es el macho de la {k}?||2
yegua|Caballo
la vaca|Toro
la gallina|Gallo
la oveja|Carnero
la cabra|Macho cabrío o chivo
abeja (reina)|Zángano
@¿En qué tipo de lugar hace su nido o casa {k}?||3
el hornero|Un nido de barro con forma de horno
el castor|Una madriguera con diques en el río
la abeja|Una colmena de cera
la hormiga|Un hormiguero bajo tierra
el topo|Galerías bajo tierra
la araña|Una tela de seda
el termes o termita|Un termitero de barro
la cotorra|Grandes nidos comunitarios de ramas
el pájaro carpintero|Un hueco en el tronco
la golondrina|Un nido de barro bajo los techos
la vizcacha|Una vizcachera, cuevas comunitarias
el conejo|Una madriguera
## deportes
@¿Qué selección ganó la Copa América {k}?||3
2021|Argentina
2024|Argentina
1993|Argentina
1991|Argentina
2019|Brasil
2015|Chile
2016 (Centenario)|Chile
2011|Uruguay
2007|Brasil
2001|Colombia
@¿Qué campeonato de Grand Slam de tenis se juega en {k}?||2
París|Roland Garros
Londres|Wimbledon
Nueva York|US Open
Melbourne|Abierto de Australia
## musica
@¿De qué país es la banda o artista {k}?||2
The Beatles|Reino Unido
Queen|Reino Unido
ABBA|Suecia
U2|Irlanda
AC/DC|Australia
Rammstein|Alemania
Maná|México
Soda Stereo|Argentina
Los Prisioneros|Chile
Café Tacvba|México
Shakira|Colombia
Juanes|Colombia
Bad Bunny|Puerto Rico
Rosalía|España
Andrea Bocelli|Italia
Édith Piaf|Francia
Bob Marley|Jamaica
Caetano Veloso|Brasil
Jorge Drexler|Uruguay
Mercedes Sosa|Argentina
Violeta Parra|Chile
Celia Cruz|Cuba
Chabuca Granda|Perú
Daddy Yankee|Puerto Rico
Björk|Islandia
## provincias
@¿En qué provincia está el lago o laguna {k}?|¿Qué lago o laguna está en {v}?|2
Lago Argentino|Santa Cruz|1
Lago Viedma|Santa Cruz|2
Lago Buenos Aires|Santa Cruz|3
Lago Fagnano|Tierra del Fuego|2
Lago Puelo|Chubut|2
Lago Futalaufquen|Chubut|3
Lago Musters|Chubut|3
Lago Lácar|Neuquén|2
Lago Aluminé|Neuquén|3
Lago Traful|Neuquén|2
Laguna Mar Chiquita|Córdoba|1
Lago San Roque|Córdoba|2
Laguna de Llancanelo|Mendoza|3
Laguna del Diamante|Mendoza|3
Laguna Brava|La Rioja|3
Laguna de los Pozuelos|Jujuy|3
Laguna Setúbal|Santa Fe|3
Laguna Iberá|Corrientes|2
Laguna de Chascomús|Buenos Aires|2
Laguna de Gómez|Buenos Aires|3
Embalse de Cabra Corral|Salta|3
Dique Los Molinos|Córdoba|3
Embalse de Ullum|San Juan|3
Embalse El Cadillal|Tucumán|3
@¿Qué río atraviesa la ciudad o provincia {k}?||3
Viedma|Río Negro
Rosario|Río Paraná
Corrientes (ciudad)|Río Paraná
Santiago del Estero (ciudad)|Río Dulce
Mendoza (provincia)|Río Mendoza
San Juan (provincia)|Río San Juan
Río Gallegos (ciudad)|Río Gallegos
Rawson|Río Chubut
Concordia|Río Uruguay
Formosa (ciudad)|Río Paraguay
## autos
@¿Qué marca usa el logo de {k}?|¿Cómo es el logo de {v}?|3
un caballo negro rampante sobre fondo amarillo|Ferrari
un toro embistiendo|Lamborghini
un tridente|Maserati
cuatro aros entrelazados|Audi
un círculo azul y blanco en cuatro partes|BMW
una estrella de tres puntas|Mercedes-Benz
un león de pie|Peugeot
dos chevrones|Citroën
un rombo|Renault
un óvalo azul con el nombre en letras blancas|Ford
una cruz dorada tipo moño|Chevrolet
tres elipses|Toyota
una H plateada|Honda
seis estrellas de las Pléyades|Subaru
tres diamantes rojos|Mitsubishi
una letra T estilizada|Tesla
una V y una W dentro de un círculo|Volkswagen
un escudo con un caballo y las palabras Stuttgart|Porsche
@¿Qué significa {k} en una ficha técnica?||3
CV|Caballos de vapor (potencia)
cc|Centímetros cúbicos de cilindrada
rpm|Revoluciones por minuto
km/h|Kilómetros por hora
Nm|Newton metro (torque)
4x2|Tracción en dos ruedas
AWD|Tracción integral en todas las ruedas
GNC|Gas natural comprimido
TDI|Diésel turbo de inyección directa (VW)
SUV|Vehículo utilitario deportivo
## espectaculos
@¿Qué es {k}?||2
el Teatro Colón|Una de las óperas más famosas del mundo, en Buenos Aires
el Teatro Cervantes|El Teatro Nacional argentino
el Teatro San Martín|El gran complejo teatral público porteño
el Teatro del Libertador|El teatro principal de Córdoba
el Teatro Argentino|El gran teatro de La Plata
el Teatro Independencia|El teatro principal de Mendoza
el Teatro El Círculo|El teatro principal de Rosario
la Scala de Milán|Un teatro de ópera famoso de Italia
la Ópera de Sídney|Un teatro con techos en forma de velas
el Royal Albert Hall|Una sala de conciertos circular de Londres
el Carnegie Hall|Una sala de conciertos famosa de Nueva York
el Teatro Bolshói|Un teatro de ballet y ópera de Moscú
el Palacio Garnier|La antigua ópera de París
el Coliseo de Roma|Un anfiteatro romano para espectáculos públicos
el Teatro de Epidauro|Un teatro griego antiguo con acústica perfecta
@¿Qué género es {k}?||2
el musical|Teatro con canciones y baile
la ópera|Teatro cantado con orquesta
la zarzuela|Teatro cantado y hablado de origen español
la opereta|Ópera ligera y cómica
el sainete|Pieza cómica breve de costumbres
el vodevil|Comedia ligera con canciones
la pantomima|Representación solo con gestos
la tragedia|Obra con final desgraciado
la comedia|Obra con humor y final feliz
el drama|Obra seria de conflictos
el stand-up|Humor de una persona contando historias al público
el teatro de títeres|Obra con muñecos manejados por titiriteros
el teatro negro|Escena oscura con objetos que brillan bajo luz negra
la revista|Espectáculo de números de humor, baile y vedettes
## naturaleza
@¿Qué es {k}?||2
un glaciar|Una masa de hielo que avanza lentamente
un fiordo|Un valle glaciar inundado por el mar
un delta|La desembocadura de un río en varios brazos
un estuario|La desembocadura ancha donde se mezcla agua dulce y salada
un archipiélago|Un grupo de islas
un istmo|Una franja de tierra que une dos territorios
un cabo|Una punta de tierra que entra en el mar
un golfo|Una gran entrada del mar en la tierra
una meseta|Una llanura elevada
una quebrada|Un paso estrecho entre montañas
un salar|Un desierto de sal
un oasis|Un lugar con agua y vegetación en el desierto
un atolón|Una isla de coral con forma de anillo
un cañón|Un valle profundo con paredes empinadas
un volcán dormido|Un volcán sin actividad reciente que puede despertar
un géiser|Un chorro de agua caliente que sale del suelo
una cascada|Una caída de agua en un río
un humedal|Una zona inundada parte del año, como un estero
una dolina|Un hundimiento del terreno por disolución de rocas
una morena|Rocas y sedimentos arrastrados por un glaciar
## historietas
@¿Cómo se llama el villano archienemigo de {k}?||2
Batman|El Guasón
Superman|Lex Luthor
Spider-Man|El Duende Verde
los X-Men|Magneto
los Vengadores|Thanos
los 4 Fantásticos|El Doctor Doom
Flash|El Flash Reverso
Sherlock Holmes|El profesor Moriarty
Hijitus|El Profesor Neurus
Popeye|Brutus
los Pitufos|Gargamel
Bob Esponja|Plankton
el Correcaminos|El Coyote
Piolín|Silvestre
## cuerpo
@¿Qué estudia o trata {k}?||3
la cardiología|El corazón
la neumología|Los pulmones
la gastroenterología|El aparato digestivo
la dermatología|La piel
la oftalmología|Los ojos
la traumatología|Huesos, músculos y articulaciones
la pediatría|Los niños
la geriatría|Los adultos mayores
la oncología|El cáncer
la hematología|La sangre
la nefrología|Los riñones
la endocrinología|Las glándulas y hormonas
la neurología|El sistema nervioso
la psiquiatría|Los trastornos mentales
la otorrinolaringología|Oído, nariz y garganta
la odontología|Los dientes
la urología|Las vías urinarias
la reumatología|Las enfermedades de las articulaciones
la alergología|Las alergias
la infectología|Las infecciones
## espacio
@¿Qué objeto es {k}?||2
Ceres|Un planeta enano en el cinturón de asteroides
Eris|Un planeta enano más allá de Neptuno
Haumea|Un planeta enano alargado más allá de Neptuno
Makemake|Un planeta enano del cinturón de Kuiper
Vesta|Uno de los asteroides más grandes
Halley|Un cometa periódico de 76 años
Hale-Bopp|Un gran cometa visible en 1997
Oumuamua|Un objeto que vino de fuera del sistema solar
Sagitario A*|El agujero negro del centro de la Vía Láctea
M87*|El primer agujero negro fotografiado
la Nebulosa de Orión|Una zona de formación de estrellas visible a simple vista
las Pléyades|Un cúmulo de estrellas jóvenes en Tauro
Alfa Centauri|El sistema estelar más cercano al Sol
Proxima b|Un planeta que orbita la estrella más cercana
Kepler-22b|Un exoplaneta en la zona habitable de su estrella
la ISS|La Estación Espacial Internacional
Tiangong|La estación espacial china
Starlink|Una red de miles de satélites de internet
## inventos
@¿Qué objeto cotidiano se inventó primero, según la historia: {k}?||3
el lápiz o la birome|El lápiz
la cuchara o el tenedor|La cuchara
los anteojos o el reloj de bolsillo|Los anteojos
el paraguas o el impermeable de goma|El paraguas
el jabón o la pasta dental en tubo|El jabón
la vela o la lámpara de aceite|La lámpara de aceite
el botón o el cierre relámpago|El botón
el ladrillo o el cemento portland|El ladrillo
el barco a vela o la máquina de vapor|El barco a vela
el abanico o el ventilador eléctrico|El abanico
@¿Qué hizo posible {k}?||2
la imprenta|Copiar libros en grandes cantidades
el telescopio|Ver astros lejanos
el microscopio|Ver microorganismos y células
la brújula|Orientarse en el mar sin ver la costa
la máquina de vapor|La Revolución industrial
la electricidad doméstica|Iluminar y usar aparatos en las casas
el teléfono|Hablar a distancia con la voz
la radio|Transmitir sonido sin cables a todos
la televisión|Ver imágenes transmitidas a distancia
internet|Conectar computadoras de todo el mundo
la vacuna|Prevenir enfermedades infecciosas
la anestesia|Operar sin dolor
la penicilina|Curar infecciones bacterianas
la heladera|Conservar alimentos fríos en casa
el avión|Cruzar océanos en horas
el GPS|Saber la ubicación exacta por satélite
el código de barras|Leer precios y productos automáticamente
el chip o circuito integrado|Achicar las computadoras
## argentina
@¿Qué prócer o personaje histórico argentino es conocido por {k}?||2
crear la bandera|Manuel Belgrano
cruzar los Andes|José de San Martín
fundar escuelas y escribir Facundo|Domingo F. Sarmiento
redactar las Bases para la Constitución|Juan Bautista Alberdi
dirigir la Gazeta de Buenos Ayres en 1810|Mariano Moreno
presidir la Primera Junta|Cornelio Saavedra
defender la frontera norte con sus gauchos|Martín Miguel de Güemes
fundar la Armada argentina|Guillermo Brown
ser el primer presidente argentino|Bernardino Rivadavia
vencer en la batalla de Caseros|Justo José de Urquiza
gobernar Buenos Aires durante dos décadas en el siglo XIX|Juan Manuel de Rosas
liderar la Revolución del Parque en 1890|Leandro N. Alem
fundar la ciudad de La Plata|Dardo Rocha
explorar la Patagonia y donar tierras para parques|Francisco P. Moreno
ser la primera mujer en votar en Argentina|Julieta Lanteri
crear la Fundación Eva Perón|Eva Perón
crear el sistema de huellas digitales|Juan Vucetich
hacer el primer vuelo sobre la cordillera en 1918|Luis Candelaria
cruzar el Río de la Plata en globo|Jorge Newbery
@¿En qué ciudad nació {k}?||3
Manuel Belgrano|Buenos Aires
José de San Martín|Yapeyú
Domingo F. Sarmiento|San Juan
Juan Bautista Alberdi|San Miguel de Tucumán
Martín Miguel de Güemes|Salta
Lionel Messi|Rosario
Diego Maradona|Lanús
Jorge Luis Borges|Buenos Aires
Julio Cortázar|Bruselas
Ernesto "Che" Guevara|Rosario
Quino|Mendoza
Mercedes Sosa|San Miguel de Tucumán
Carlos Gardel|Toulouse, según la mayoría de los historiadores
Juan Domingo Perón|Lobos
Raúl Alfonsín|Chascomús
Astor Piazzolla|Mar del Plata
René Favaloro|La Plata
## mitologia
@¿Qué criatura del folclore latinoamericano es {k}?||3
el Pombero|Un duende del litoral que protege a los pájaros
el Lobizón|El séptimo hijo varón que se transforma en lobo
el Familiar|Un perro negro que custodia ingenios azucareros
la Telesita|Una joven santiagueña que baila hasta morir en una fiesta
el Kurupí|Un ser guaraní de la fertilidad y la selva
el Yasí Yateré|Un duendecito rubio que silba a la siesta
la Salamanca|Una cueva donde se hacen pactos con el diablo
la Mulánima|Un alma en pena con forma de mula
el Chupacabras|Una criatura que ataca al ganado en leyendas modernas
la Llorona|Una mujer que llora buscando a sus hijos
el Sombrerón|Un ser de sombrero enorme del folclore centroamericano
el Coquena|Un protector de las vicuñas en la Puna
el Ucumar|Un ser parecido a un oso del noroeste
la Difunta Correa|Una figura de devoción popular de San Juan
## refranes
@Completá el refrán: «{k}…»||2
A Dios rogando|y con el mazo dando
Antes se agarra al mentiroso|que al rengo
Cada maestrito|con su librito
Cuando una puerta se cierra|otra se abre
Dios aprieta|pero no ahorca
Donde hubo fuego|cenizas quedan
El que siembra vientos|cosecha tempestades
El que tiene padrino|se bautiza
Es más fácil decirlo|que hacerlo
Más vale ser cabeza de ratón|que cola de león
No hay mal|que por bien no venga
Nunca es tarde|si la dicha es buena
Pueblo chico|infierno grande
Quien a hierro mata|a hierro muere
Quien calla|otorga
Quien no arriesga|no gana
Roma no se hizo|en un día
Ser como el perro del hortelano|que ni come ni deja comer
Lo que natura no da|Salamanca no presta
A otro perro|con ese hueso
## espectaculos
@¿Qué artista argentino es conocido como {k}?||2
"la Diva de los teléfonos"|Susana Giménez
"la Chiqui"|Mirtha Legrand
"la Negra" del folklore|Mercedes Sosa
"el Polaco" del tango|Roberto Goyeneche
"el Flaco" del rock|Luis Alberto Spinetta
"el Indio"|Carlos Alberto Solari
"la Mona"|Carlos Jiménez
"el Potro"|Rodrigo Bueno
"la Sole"|Soledad Pastorutti
"el Chaqueño"|Oscar Palavecino
@¿Qué hacía o hace {k}?||2
Les Luthiers|Humor musical con instrumentos inventados
Tato Bores|Monólogos de humor político en TV
Pepe Biondi|Humor de slapstick en TV
Alberto Olmedo|Comedia en cine y televisión
Niní Marshall|Humor con personajes como Catita
Luis Sandrini|Comedia en el cine de la época de oro
Tita Merello|Actuar y cantar tangos
Libertad Lamarque|Cantar y actuar en cine, "la novia de América"
Marcelo Tinelli|Conducir programas de entretenimiento
Guillermo Francella|Actuar en comedia y drama
Julio Bocca|Bailar ballet clásico
Paloma Herrera|Bailar ballet clásico
Antonio Gasalla|Humor con personajes en TV y teatro
Enrique Pinti|Monólogos en "Salsa criolla"
Diego Capusotto|Humor absurdo en TV
Fuerza Bruta|Espectáculos de acrobacia y efectos
Midachi|Humor en trío
Tato Pavlovsky|Escribir y actuar teatro de vanguardia
@¿En qué obra o espectáculo aparece la canción o número {k}?||3
"No llores por mí, Argentina"|Evita (musical)
"Memory"|Cats
"El fantasma de la ópera" (tema)|El fantasma de la ópera
"Nessun dorma"|Turandot
"La donna è mobile"|Rigoletto
"Habanera"|Carmen
"Libiamo ne' lieti calici"|La traviata
"Danza de los pequeños cisnes"|El lago de los cisnes
"Vals de las flores"|El cascanueces
"Hakuna Matata"|El rey león
## naturaleza
@¿Qué animal o planta es típico de la ecorregión {k}?||3
la Puna|La vicuña
la selva paranaense|El yaguareté
las yungas|El tucán
el Chaco seco|El quebracho colorado
el espinal|El algarrobo
la pampa|El ñandú
el monte|La jarilla
la estepa patagónica|El guanaco
el bosque andino patagónico|El huemul
los esteros del Iberá|El yacaré
el mar argentino|La ballena franca austral
la Antártida|El pingüino emperador
los Andes centrales|El cóndor andino
@¿Cómo se llama la cría o el estado joven de {k}?||2
la rana|Renacuajo
la mariposa|Oruga
el mosquito|Larva acuática
el escarabajo|Larva
la libélula|Ninfa
el pez|Alevín
la gallina|Pollito
el canguro|Cría en la bolsa
la tortuga|Tortuguita recién nacida
## futbol
@¿En qué año ganó Argentina {k}?||2
su primer Mundial|1978
su segundo Mundial|1986
su tercer Mundial|2022
la Copa América en el Maracaná|2021
el oro olímpico en Atenas|2004
el oro olímpico en Pekín|2008
el Mundial juvenil sub-20 con Messi|2005
la Finalissima ante Italia|2022
la Copa Confederaciones|1992
la Copa América en Estados Unidos|2024
@¿Contra qué selección jugó Argentina la final del Mundial {k}?||2
1930|Uruguay
1978|Países Bajos
1986|Alemania Federal
1990|Alemania Federal
2014|Alemania
2022|Francia
@¿Qué apodo tiene la selección argentina de {k}?||2
rugby|Los Pumas
hockey femenino|Las Leonas
hockey masculino|Los Leones
básquet (la del oro 2004)|La Generación Dorada
fútbol (con Scaloni)|La Scaloneta
handball masculino|Los Gladiadores
handball femenino|La Garra
básquet femenino|Las Gigantes
fútbol para ciegos|Los Murciélagos
## idiomas
@¿Cómo se dice «gracias» en {k}?|¿En qué idioma «{v}» quiere decir «gracias»?|2
inglés|Thank you|1
francés|Merci|1
italiano|Grazie|1
portugués|Obrigado|1
alemán|Danke|1
neerlandés|Dank je
sueco|Tack|3
noruego|Takk|3
danés|Tak|3
finés|Kiitos|3
ruso|Spasibo
polaco|Dziękuję|3
checo|Děkuji|3
griego|Efcharistó|3
turco|Teşekkürler|3
árabe|Shukran
hebreo|Todá|3
hindi|Dhanyavaad|3
chino mandarín|Xièxie
japonés|Arigatō|1
coreano|Kamsahamnida
suajili|Asante|3
húngaro|Köszönöm|3
rumano|Mulțumesc|3
hawaiano|Mahalo
guaraní|Aguyje|3
catalán|Gràcies
euskera|Eskerrik asko|3
indonesio|Terima kasih|3
latín|Gratias|2
@¿Cómo se saluda («hola») en {k}?|¿En qué idioma «{v}» es un saludo como «hola»?|2
inglés|Hello|1
francés|Bonjour|1
italiano|Ciao|1
portugués|Olá|1
alemán|Hallo
ruso|Privet|3
japonés|Konnichiwa
chino mandarín|Nǐ hǎo
coreano|Annyeonghaseyo|3
hebreo|Shalom
hindi|Namasté
suajili|Jambo
hawaiano|Aloha|1
finés|Hei|3
sueco|Hej|3
griego|Yassou|3
turco|Merhaba|3
polaco|Cześć|3
húngaro|Szia|3
@¿Cómo se dice «agua» en {k}?|¿En qué idioma «{v}» quiere decir «agua»?|2
inglés|Water|1
francés|Eau
italiano|Acqua|1
portugués|Água|1
alemán|Wasser
latín|Aqua
japonés|Mizu|3
ruso|Voda|3
griego|Neró|3
turco|Su|3
suajili|Maji|3
hawaiano|Wai|3
guaraní|Y|3
quechua|Yaku|3
náhuatl|Atl|3
hebreo|Mayim|3
finés|Vesi|3
@¿De qué idioma viene la palabra «{k}»?||2
chocolate|Náhuatl
tomate|Náhuatl
almohada|Árabe
aceite|Árabe
ojalá|Árabe
ajedrez|Árabe|3
kiosco|Turco|3
yogur|Turco|3
robot|Checo|3
tsunami|Japonés
karaoke|Japonés
cancha|Quechua|3
choclo|Quechua
palta|Quechua
ananá|Guaraní
yaguareté|Guaraní
hamaca|Taíno|3
canoa|Taíno|3
huracán|Taíno|3
champú|Hindi|3
kindergarten|Alemán
ballet|Francés
pizza|Italiano|1
## monedas
@¿Qué moneda usaba {k} antes del euro?|¿Qué país usaba la moneda «{v}» antes del euro?|2
Alemania|Marco alemán|1
Francia|Franco francés|1
Italia|Lira italiana|1
España|Peseta|1
Portugal|Escudo portugués
Grecia|Dracma
Países Bajos|Florín neerlandés
Austria|Chelín austríaco|3
Bélgica|Franco belga
Finlandia|Marco finlandés|3
Irlanda|Libra irlandesa|3
Eslovenia|Tólar|3
Eslovaquia|Corona eslovaca|3
Estonia|Corona estonia|3
Letonia|Lats|3
Lituania|Litas|3
Malta|Lira maltesa|3
Chipre|Libra chipriota|3
Croacia|Kuna|3
@¿A qué moneda corresponde el símbolo {k}?|¿Cuál es el símbolo de {v}?|2
€|el euro|1
£|la libra esterlina|1
₹|la rupia india
₩|el won surcoreano|3
₽|el rublo ruso
₺|la lira turca|3
₪|el nuevo séquel israelí|3
₱|el peso filipino|3
฿|el baht tailandés|3
₴|la grivna ucraniana|3
₫|el dong vietnamita|3
₦|la naira nigeriana|3
₡|el colón costarricense|3
₲|el guaraní paraguayo
₿|el bitcoin
@¿Qué animal aparece en el billete argentino de {k} de la serie de animales autóctonos?|¿En qué billete argentino de la serie de animales autóctonos aparece {v}?|2
20 pesos|el guanaco
50 pesos|el cóndor andino
100 pesos|la taruca|3
200 pesos|la ballena franca austral
500 pesos|el yaguareté
1000 pesos|el hornero
@¿Qué moneda tuvo Argentina {k}?||3
entre 1881 y 1969|el peso moneda nacional
entre 1970 y 1983|el peso ley 18.188
entre 1983 y 1985|el peso argentino
entre 1985 y 1991|el austral|2
desde 1992|el peso (convertible al principio)|2
@¿Cómo se llama la centésima parte del {k}?||3
rublo ruso|el kopek
zloty polaco|el grosz
rupia india|el paisa
lira turca|el kuruş
libra esterlina|el penique|2
corona checa|el haléř
## tecnologia
@¿Quién creó el lenguaje de programación {k}?|¿Qué lenguaje de programación creó {v}?|3
Python|Guido van Rossum
Java|James Gosling
C|Dennis Ritchie
C++|Bjarne Stroustrup
PHP|Rasmus Lerdorf
Ruby|Yukihiro Matsumoto
C#|Anders Hejlsberg
Swift|Chris Lattner
Pascal|Niklaus Wirth
Lisp|John McCarthy
Perl|Larry Wall
@¿Qué significa el código de error {k} de una página web?|¿Qué código de respuesta web significa «{v}»?|3
404|Página no encontrada|2
200|Todo bien (OK)
500|Error interno del servidor
403|Acceso prohibido
301|Movida de forma permanente
401|No autorizado (falta iniciar sesión)
503|Servicio no disponible
418|Soy una tetera (un chiste de programadores)
@¿Qué empresa fabricó la consola {k}?|¿Qué consola de videojuegos fabricó {v}?|2
PlayStation|Sony|1
Xbox|Microsoft|1
Switch|Nintendo|1
Mega Drive|Sega
Atari 2600|Atari
Neo Geo|SNK|3
TurboGrafx-16|NEC|3
Steam Deck|Valve|3
## inventos
@¿Qué hizo el argentino {k}?|¿Qué argentino hizo esto: {v}?|2
Ladislao Biro|Patentó el bolígrafo (la birome)
Juan Vucetich|Creó un sistema de identificación por huellas digitales
Luis Agote|Hizo transfusiones de sangre sin que se coagulara (con citrato)|3
Quirino Cristiani|Hizo el primer largometraje animado del mundo|3
René Favaloro|Desarrolló la cirugía de bypass coronario
Julio Palmaz|Inventó un stent para destapar arterias|3
@¿En qué siglo apareció {k}?||2
la imprenta de tipos móviles de Gutenberg|XV
el telescopio|XVII
la máquina de vapor de Watt|XVIII
el teléfono|XIX
la lamparita eléctrica|XIX
el avión|XX
la pólvora (en China)|IX|3
la brújula (en China)|XI|3
el papel (en China)|II|3
los anteojos|XIII|3
el microscopio|XVI|3
el automóvil a nafta|XIX
la vacuna contra la viruela|XVIII|3
el pararrayos|XVIII|3
el globo aerostático|XVIII|3
el cine|XIX
la fotografía|XIX
el teléfono celular|XX
la World Wide Web|XX
el transistor|XX|3
@¿Qué invento o creación se asocia con los hermanos {k}?|¿Qué hermanos se asocian con {v}?|2
Wright|el avión
Lumière|el cinematógrafo
Montgolfier|el globo aerostático|3
Kellogg|los copos de maíz (corn flakes)|3
Dassler|las marcas Adidas y Puma|3
@¿Qué inventó o creó {k}?|¿Qué mujer inventó o creó {v}?|3
Hedy Lamarr|el salto de frecuencia, base del wifi y el bluetooth
Mary Anderson|el limpiaparabrisas
Josephine Cochrane|el lavavajillas
Stephanie Kwolek|el kevlar
Grace Hopper|uno de los primeros compiladores
Margaret Knight|la máquina de bolsas de papel de fondo plano
Ruth Wakefield|las galletitas con chips de chocolate
Melitta Bentz|el filtro de papel para café
Ada Lovelace|el primer algoritmo pensado para una máquina
## espacio
@¿Qué país o agencia lanzó {k}?||3
el Sputnik 1|Unión Soviética|2
el Apolo 11|Estados Unidos|1
la sonda Chang'e 4|China
la misión Chandrayaan-3|India
la sonda Hayabusa2|Japón
la sonda Rosetta|Agencia Espacial Europea
la nave Vostok 1|Unión Soviética
la sonda Tianwen-1|China
el satélite SAOCOM 1A|Argentina
el satélite ARSAT-1|Argentina|2
@¿Qué hito espacial logró {k}?|¿Quién logró esto: {v}?|2
Yuri Gagarin|Fue el primer ser humano en el espacio (1961)|1
Valentina Tereshkova|Fue la primera mujer en el espacio (1963)
Alexei Leonov|Hizo la primera caminata espacial (1965)|3
Neil Armstrong|Fue el primero en pisar la Luna (1969)|1
Laika|Fue el primer animal en orbitar la Tierra (1957)
Valeri Polyakov|Pasó 437 días seguidos en el espacio, el récord|3
Dennis Tito|Fue el primer turista espacial (2001)|3
Gene Cernan|Fue el último en caminar sobre la Luna (1972)|3
Buzz Aldrin|Fue el segundo en pisar la Luna
@¿A qué distancia aproximada está {k}?||3
la Luna de la Tierra|384.000 km|2
el Sol de la Tierra|150 millones de km|2
la estrella Próxima Centauri del Sol|4,2 años luz
la galaxia de Andrómeda|2,5 millones de años luz
la Estación Espacial Internacional del suelo|400 km
Neptuno del Sol|4.500 millones de km
la órbita de los satélites geoestacionarios|36.000 km
@¿Qué es {k}?||3
el Hubble|Un telescopio espacial lanzado en 1990
el James Webb|Un telescopio espacial infrarrojo lanzado en 2021
ALMA|Un conjunto de radiotelescopios en el desierto de Atacama
El Leoncito|Un complejo astronómico en San Juan
Arecibo|Un radiotelescopio de Puerto Rico que colapsó en 2020
Kepler|Un telescopio espacial que buscaba planetas en otras estrellas
@¿Qué gas forma la mayor parte de la atmósfera de {k}?||3
la Tierra|Nitrógeno|2
Marte|Dióxido de carbono
Venus|Dióxido de carbono
Júpiter|Hidrógeno
Saturno|Hidrógeno
Titán (luna de Saturno)|Nitrógeno
Ío (luna de Júpiter)|Dióxido de azufre
## historietas
@¿Quién es {k} en Mafalda?|¿Qué personaje de Mafalda es {v}?|1
Manolito|el hijo del almacenero que piensa en plata
Susanita|la que sueña con casarse y tener hijitos
Felipe|el soñador tímido que odia ir a la escuela
Miguelito|el más chico y despistado de la barra
Libertad|la más bajita y rebelde del grupo|2
Guille|el hermanito menor de Mafalda
Burocracia|la tortuga de Mafalda|2
@¿Quién es {k} en las historietas de Patoruzú?|¿Qué personaje de Patoruzú es {v}?|2
Isidoro Cañones|el ahijado porteño, fiestero y vago
Upa|el hermano menor, grandote e inocente
la Chacha|la cocinera que lo crió
Pampero|el caballo de Patoruzú
el Coronel Cañones|el tío militar de Isidoro|3
@¿Quién es {k} en Snoopy (Peanuts)?|¿Qué personaje de Peanuts es {v}?|2
Snoopy|el perro de Charlie Brown|1
Woodstock|el pajarito amarillo amigo de Snoopy
Linus|el que nunca suelta su mantita
Lucy|la mandona que atiende un consultorio por 5 centavos
Schroeder|el que toca un pianito de juguete
Peppermint Patty|la deportista que le dice «Chuck» a Charlie Brown|3
Sally|la hermanita de Charlie Brown
Pig-Pen|el que siempre anda envuelto en una nube de tierra|3
@¿Quién es {k} en Astérix?|¿Qué personaje de Astérix es {v}?|2
Obélix|el que se cayó de chico en la marmita de poción
Panorámix|el druida que prepara la poción mágica
Ideafix|el perrito de Obélix
Abraracúrcix|el jefe de la aldea
Asuranceturix|el bardo que canta tan mal que lo atan|3
## refranes
@¿Cómo sigue el refrán «{k}…»?||2
A buen entendedor|pocas palabras bastan
Arrieros somos|y en el camino andamos
Con la vara que midas|serás medido
Cuando las barbas de tu vecino veas pelar|pon las tuyas a remojar|3
De grano en grano|llena la gallina el buche
Despacio se va|lejos
Dios le da pan|a quien no tiene dientes
El que espera|desespera
El que nace barrigón|es al ñudo que lo fajen|3
El que no corre|vuela
El que quiere celeste|que le cueste
En la variedad|está el gusto
Errar es|humano|1
Hablando del rey de Roma|por la puerta asoma
La avaricia|rompe el saco
La cabra siempre|tira al monte
La práctica|hace al maestro|1
La unión|hace la fuerza|1
Lo que mal empieza|mal termina
Los niños y los borrachos|siempre dicen la verdad
Más ven cuatro ojos|que dos
No hay atajo|sin trabajo
No se puede estar|en misa y en la procesión
No se ganó Zamora|en una hora|3
Para muestra|basta un botón
Perro que no camina|no encuentra hueso
Por la plata|baila el mono
Quien da primero|da dos veces
Quien guarda|halla
Quien mal anda|mal acaba
Sarna con gusto|no pica
Se dice el pecado|pero no el pecador
Después de la tormenta|siempre llega la calma
Un clavo|saca otro clavo|1
Vísteme despacio|que estoy apurado
Gallina vieja|hace buen caldo
El ojo del amo|engorda el ganado|3
Las apariencias|engañan|1
No hay que vender la piel del oso|antes de cazarlo
No muerdas la mano|que te da de comer
Cría fama|y échate a dormir
Lo que se hereda|no se roba
Al que le pica|que se rasque
Barco grande|ande o no ande
En martes|ni te cases ni te embarques
Hoy por ti|mañana por mí
Juntos pero no|revueltos
Mientras hay vida|hay esperanza
Mucho ruido|y pocas nueces
Nobleza|obliga
## cuerpo
@¿Qué parte del cuerpo produce {k}?|¿Qué produce {v}?|2
la bilis|el hígado
la insulina|el páncreas
la orina|los riñones|1
los glóbulos rojos|la médula ósea
la saliva|las glándulas salivales|1
las lágrimas|las glándulas lagrimales|1
la tiroxina|la tiroides|3
la adrenalina|las glándulas suprarrenales|3
la melatonina|la glándula pineal|3
la leche materna|las glándulas mamarias
la hormona del crecimiento|la hipófisis|3
@¿Qué es, en palabras simples, {k}?|¿Cómo se llama en medicina {v}?|2
la epistaxis|el sangrado de nariz
la cefalea|el dolor de cabeza
el singulto|el hipo|3
la pirosis|la acidez de estómago|3
el prurito|la picazón
la halitosis|el mal aliento
la otalgia|el dolor de oído|3
la odontalgia|el dolor de muelas|3
la alopecia|la caída del pelo
la disfonía|la ronquera|3
el bruxismo|apretar o rechinar los dientes
la cinetosis|el mareo en los viajes|3
## espectaculos
@¿Qué programa de la televisión argentina condujo {k}?|¿Quién condujo el programa {v}?|2
Mirtha Legrand|Almorzando con Mirtha Legrand|1
Susana Giménez|Hola Susana|1
Marcelo Tinelli|Videomatch
Guido Kaczka|Los 8 escalones
Silvio Soldán|Feliz Domingo
Mario Pergolini|Caiga Quien Caiga
Andy Kusnetzoff|Podemos hablar
Gerardo Sofovich|La noche del domingo|3
Roberto Galán|Yo me quiero casar, ¿y usted?|3
Santiago del Moro|Gran Hermano (desde 2022)
Jorge Rial|Intrusos
Juan Alberto Badía|Badía y Compañía|3
Pipo Mancera|Sábados Circulares|3
@¿Qué hace un {k} en el circo?|¿Cómo se llama el artista de circo que hace esto: {v}?|1
malabarista|Lanza y atrapa objetos sin que se le caigan
equilibrista|Camina por una cuerda floja sin caerse
contorsionista|Dobla el cuerpo en posiciones increíbles
trapecista|Hace acrobacias colgado de un trapecio
faquir|Se acuesta sobre clavos o camina sobre brasas
mimo|Actúa sin hablar, solo con gestos
ventrílocuo|Habla sin mover los labios y hace hablar a un muñeco|2
escapista|Se libera de cadenas, esposas y encierros|2
payaso|Hace reír con torpezas, maquillaje y nariz roja
## naturaleza
@¿En qué provincia está {k}?|¿Qué maravilla natural está en {v}?|2
el cerro de los Siete Colores|Jujuy
el Valle de la Luna|San Juan
los Esteros del Iberá|Corrientes
la Península Valdés|Chubut
el glaciar Perito Moreno|Santa Cruz|1
el Talampaya|La Rioja
la Quebrada de las Conchas|Salta
el cerro Champaquí|Córdoba|3
el volcán Lanín|Neuquén
los Saltos del Moconá|Misiones|3
el cerro Aconcagua|Mendoza|1
el Puente del Inca|Mendoza
la Payunia|Mendoza|3
las Termas de Río Hondo|Santiago del Estero
el cerro Fitz Roy|Santa Cruz
el Bosque Petrificado Sarmiento|Chubut|3
@¿Qué tipo de nube es {k}?||2
el cúmulo|Blanca y algodonosa, de buen tiempo
el cumulonimbo|Enorme y alta, trae tormentas
el cirro|Alta, fina, como plumas
el estrato|Una capa gris pareja que tapa el cielo
el nimboestrato|Una capa oscura que trae lluvia continua|3
## futbol
@¿Quién ganó el Balón de Oro {k}?||3
1998|Zinedine Zidane
1999|Rivaldo
2000|Luís Figo
2001|Michael Owen
2002|Ronaldo Nazário
2003|Pavel Nedvěd
2004|Andriy Shevchenko
2005|Ronaldinho
2006|Fabio Cannavaro
2007|Kaká
2008|Cristiano Ronaldo
2018|Luka Modrić
2022|Karim Benzema
2023|Lionel Messi|2
2024|Rodri
@¿En qué club debutó {k}?||2
Diego Maradona|Argentinos Juniors|1
Gabriel Batistuta|Newell's Old Boys
Carlos Tevez|Boca Juniors
Sergio Agüero|Independiente
Ángel Di María|Rosario Central
Javier Mascherano|River Plate
Pablo Aimar|River Plate
Lautaro Martínez|Racing Club
Julián Álvarez|River Plate
Mario Kempes|Instituto de Córdoba|3
Juan Sebastián Verón|Estudiantes de La Plata
Daniel Passarella|Sarmiento de Junín|3
@¿Quién fue el técnico de Argentina en el Mundial {k}?||2
1978|César Luis Menotti|1
1986|Carlos Bilardo|1
1994|Alfio Basile
1998|Daniel Passarella
2002|Marcelo Bielsa
2006|José Pékerman
2010|Diego Maradona
2014|Alejandro Sabella
2018|Jorge Sampaoli
## curiosos
@¿Qué significa la sigla {k}?|¿Cuál es la sigla de «{v}»?|2
ONU|Organización de las Naciones Unidas|1
OMS|Organización Mundial de la Salud
UNICEF|Fondo de las Naciones Unidas para la Infancia
FIFA|Federación Internacional de Fútbol Asociación
NASA|Administración Nacional de Aeronáutica y del Espacio
OTAN|Organización del Tratado del Atlántico Norte
OVNI|Objeto volador no identificado|1
DNI|Documento Nacional de Identidad|1
AFA|Asociación del Fútbol Argentino|1
INTA|Instituto Nacional de Tecnología Agropecuaria|3
CONICET|Consejo Nacional de Investigaciones Científicas y Técnicas|3
UBA|Universidad de Buenos Aires|1
ONG|Organización no gubernamental
IVA|Impuesto al Valor Agregado
PBI|Producto Bruto Interno
IA|Inteligencia artificial|1
UNESCO|Organización de las Naciones Unidas para la Educación, la Ciencia y la Cultura|3
INDEC|Instituto Nacional de Estadística y Censos|3
## animales
@¿Cuántas patas tiene {k}?||1
una araña|8
un insecto|6
un cangrejo|10
un escorpión|8
una hormiga|6
una mariposa|6
un camarón|10|2
una garrapata (adulta)|8|2
una serpiente|0
un avestruz|2
un caballo|4
@¿En qué es el animal más rápido {k}?|¿Cuál es el animal más rápido {v}?|2
el guepardo|en tierra
el halcón peregrino|en el aire, en picada
el pez vela|en el agua|3
el galgo|entre los perros|3
el avestruz|entre las aves que corren
@¿Qué animal es símbolo nacional de {k}?|¿De qué país es símbolo nacional {v}?|2
Nueva Zelanda|el kiwi
China|el panda gigante
India|el tigre de Bengala
Estados Unidos|el águila calva
Francia|el gallo galo
Guatemala|el quetzal
Sudáfrica|el springbok (una gacela)|3
Canadá|el castor
Tailandia|el elefante
México|el águila real
Argentina|el hornero
## comida
@¿Qué bebida es típica de {k}?|¿En qué país es típico tomar {v}?|2
Japón|el sake
México|el tequila|1
Francia|el champán
Brasil|la caipiriña
Cuba|el mojito
Grecia|el ouzo|3
Corea del Sur|el soju|3
Italia|el limoncello
Puerto Rico|la piña colada
India|el lassi|3
Bolivia|el singani|3
Portugal|el vino de Oporto
Argentina|el fernet con cola|1
Turquía|el ayran|3
## historia
@¿Qué civilización construyó {k}?|¿Qué construyó la civilización {v}?|2
Machu Picchu|inca|1
Chichén Itzá|maya
Tenochtitlan|azteca (mexica)
el Partenón|griega|1
el Coliseo|romana|1
las pirámides de Giza|egipcia|1
Petra|nabatea|3
Angkor Wat|jemer|3
la Gran Muralla|china|1
Persépolis|persa|3
Cartago|fenicia|3
la Alhambra|andalusí (nazarí)|3
el Taj Mahal|mogol|3
## ciencia
@¿Qué descubrió o estudió la científica {k}?|¿Qué científica se asocia con {v}?|3
Marie Curie|el radio y el polonio|1
Rosalind Franklin|la «Fotografía 51», clave para ver la forma del ADN
Lise Meitner|la explicación de la fisión nuclear
Cecilia Payne|que las estrellas están hechas sobre todo de hidrógeno y helio
Jocelyn Bell Burnell|los púlsares
Barbara McClintock|los genes saltarines (transposones)
Vera Rubin|pruebas de la materia oscura en las galaxias
Emmy Noether|el teorema que une simetrías y leyes de conservación
Henrietta Leavitt|la relación entre brillo y período de las estrellas cefeidas
Dorothy Hodgkin|la estructura de la penicilina y la vitamina B12
Chien-Shiung Wu|la violación de la paridad en física de partículas
Katalin Karikó|las bases de las vacunas de ARN mensajero
## deportes
@¿En qué deporte se usa la palabra «{k}»?||2
deuce|Tenis
birdie|Golf
try|Rugby
home run|Béisbol|1
touchdown|Fútbol americano|1
ippon|Judo|3
touché|Esgrima
chukker|Polo|3
spare|Bowling|3
crawl|Natación
knockout|Boxeo|1
volcada|Básquet
scrum|Rugby
eagle|Golf|3
pole position|Automovilismo
kata|Karate|3
bullseye|Dardos
## argentina
@¿Qué producción es típica de {k}?|¿Qué zona argentina es famosa por su producción de {v}?|2
Mendoza|vino|1
el Alto Valle de Río Negro|manzanas y peras
Misiones|yerba mate|1
Tucumán|caña de azúcar y limones
Chaco|algodón
la Pampa húmeda|soja, trigo y maíz
Corrientes|arroz|3
Tierra del Fuego|electrónica (celulares, televisores)|3
Vaca Muerta (Neuquén)|petróleo y gas
## mitologia
@¿Quién es {k} en la mitología nórdica?|¿Cómo se llama en la mitología nórdica {v}?|2
Odín|el padre de los dioses|1
Thor|el dios del trueno, con su martillo|1
Loki|el dios del engaño
Freyja|la diosa del amor y la fertilidad
Heimdall|el guardián del puente del arcoíris|3
Baldur|el dios de la luz y la belleza|3
Hel|la diosa del reino de los muertos|3
Tyr|el dios de la guerra que perdió una mano|3
## arte
@¿Qué artista argentino hizo «{k}»?|¿Qué obra es de {v}?|2
Manifestación|Antonio Berni
Sin pan y sin trabajo|Ernesto de la Cárcova
La vuelta del malón|Ángel Della Valle|3
Un alto en el campo|Prilidiano Pueyrredón|3
El Partenón de libros|Marta Minujín
La civilización occidental y cristiana|León Ferrari|3
## palabras
@¿Qué es «{k}», con tilde?||2
té|una bebida
sé|del verbo saber (o ser)
más|una cantidad (adverbio)
tú|un pronombre personal
sí|una afirmación
dé|del verbo dar
mí|un pronombre (como en «a mí»)
''';
