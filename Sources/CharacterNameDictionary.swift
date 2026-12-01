// Given names from Faker v37.4.0 (ru_RU and en_US) and additional dialogue names.
// https://github.com/joke2k/faker/tree/v37.4.0/faker/providers/person
// See Licenses/Faker.txt. Ambiguous forms are omitted.
enum CharacterNameDictionary {
    static let men = Set("""
    aaron adam adrian alan albert alec alejandro alexander alfred allen alvin andre andres andrew anthony antonio
    arthur austin barry ben benjamin bernard bill billy blake bob bobby brad bradley brady brandon brendan brent
    brett brian bruce bryan bryce caleb calvin cameron carl carlos cesar chad charles chase christian christopher
    clarence clayton clifford clinton cody cole colin collin colton connor corey cory craig cristian curtis dale
    dalton damon dan daniel danny darin darius darrell darren darryl daryl dave david dean dennis derek derrick
    devin devon dillon dominic don donald douglas duane dustin dwayne dylan earl eddie edgar eduardo edward edwin
    elijah eric erik ernest ethan eugene evan fernando francisco frank franklin fred frederick gabriel garrett
    gary gavin gene geoffrey george gerald gilbert glen glenn gordon grant greg gregg gregory guy harold harry
    hayden hector henry herbert howard hunter ian isaac isaiah ivan jack jackson jacob jake james jared jason
    javier jay jeff jeffery jeffrey jeremiah jeremy jermaine jerome jerry jesus jim jimmy joe joel john johnathan
    johnny jon jonathan jonathon jorge jose joseph joshua juan julian justin karl keith kenneth kent kevin kirk
    kristopher kurt kyle lance larry lawrence leon leonard leroy lester levi liam logan lonnie louis lucas luis
    luke malik manuel marc marco marcus mario mark martin marvin mason mathew matt matthew maurice max maxwell
    melvin michael micheal miguel mike mitchell nathan nathaniel neil nicholas nicolas noah norman oliver omar
    oscar parker patrick paul pedro perry peter philip phillip preston ralph randall randy raul ray raymond
    reginald ricardo richard rick rickey ricky robert roberto rodney roger ronald ronnie ross roy ruben russell
    ryan samuel scott sean sergio seth shane shaun shawn simon spencer stanley stephen steve steven stuart tanner
    terrance terrence theodore thomas tim timothy todd tom tommy tony travis trevor tristan troy tyler tyrone
    vernon victor vincent walter warren wayne wesley william willie wyatt xavier zachary август авдей аверкий
    аверьян авксентий автоном агап агафон аггей адам адриан азарий аким александр алексей амвросий амос ананий
    анатолий андрей андрон андроник аникей аникита анисим антип антон антонин аполлинарий аполлон арефий аристарх
    аркадий арсений артем артемий артур архип аскольд афанасий афиноген бажен богдан болеслав борис борислав боян
    брайан бронислав будимир вадим валентин валерий валерьян варлаам варфоломей василий вацлав велимир венедикт
    вениамин викентий виктор викторин виссарион виталий владилен владимир владислав владлен влас всеволод всемил
    всеслав вышеслав вячеслав гаврила галактион гедеон геннадий георгий герасим герман глеб гордей гостомысл
    гремислав григорий гурий давыд даниил данила дементий демид демьян денис джеймс джейсон джек джон дмитрий
    добромысл доброслав дорофей дэвид евгений евграф евдоким евлампий евсей евстафий евстигней егор елизар елисей
    емельян епифан еремей ермил ермолай ерофей ефим ефрем захар зиновий зосима иван игнатий игорь измаил изот
    изяслав иларион илья иннокентий иосиф ипат ипатий ипполит ираклий исай исидор казимир каллистрат капитон карл
    карп касьян ким кир кирилл клавдий климент кондрат кондратий конон константин корнил кузьма куприян лавр
    лаврентий ладимир ладислав лазарь лев леон леонид леонтий лестер лонгин лука лукьян лучезар любим любомир
    любосмысл майкл макар максим максимильян мариан марк мартын мартьян матвей мефодий мечислав милан милен милий
    милован мина мир мирон мирослав митофан михаил михей модест моисей мокей мстислав назар наркис натан наум
    нестор никандр никанор никита никифор никодим николай никон нифонт олег олимпий онуфрий орест осип остап
    остромир павел панкрат панкратий пантелеймон панфил парамон парфен пахом петр пимен питер платон пол поликарп
    порфирий потап пров прокл прокофий прохор радим радислав радован ратибор ратмир рауль роберт родион роман
    ростислав рубен руслан рюрик савва савватий савелий самсон самуил светозар святополк святослав севастьян
    селиван селиверст семен серафим сергей сигизмунд сидор сила силантий сильвестр симон сократ соломон софон
    софрон спартак спиридон станимир станислав степан стоян тарас твердислав творимир терентий тимофей тимур тит
    тихон том томас тревор трифон трофим ульян устин фадей федор федосий федот феликс феоктист феофан ферапонт
    филарет филимон филипп фирс флорентин фока фома фортунат фотий франклин фрол харитон харлампий христофор
    чарльз чеслав эдуард эмиль эммануил эраст эрнест эрнст ювеналий юлиан юлий юрий яков якуб ян януарий ярополк
    ярослав
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    static let women = Set("""
    abigail adriana adrienne aimee alejandra alexa alexandra alexandria alice alicia alisha alison allison alyssa
    amanda amber amy ana andrea angela angelica angie anita ann anna anne annette april ariana ariel ashlee audrey
    autumn bailey barbara becky belinda beth bethany betty beverly bianca bonnie brandi brandy breanna brenda
    briana brianna bridget brittany brittney brooke caitlin caitlyn candace candice carla carly carmen carol
    caroline carolyn carrie cassandra cassidy cassie catherine cathy charlene charlotte chelsea chelsey cheryl
    cheyenne chloe christie christina christine christy cindy claire claudia colleen connie courtney cristina
    crystal cynthia daisy dana danielle darlene dawn deanna debbie deborah debra denise desiree destiny diamond
    diana diane dominique donna doris dorothy ebony eileen elaine elena elizabeth ellen ellie emily emma erica
    erika erin evelyn faith felicia frances gabriela gabriella gabrielle gail gina glenda gloria grace gwendolyn
    hailey haley hannah hayley heather heidi helen holly irina isabel isabella jackie jaclyn jacqueline jade jane
    janet janice jasmin jasmine jean jeanette jeanne jenna jennifer jenny jessica jill jillian joan joann joanna
    joanne jocelyn jodi jody joy joyce judith judy julia julie kaitlin kaitlyn kara karen kari karina karla
    katelyn katherine kathleen kathryn kathy katie katrina kayla kaylee kelli kellie kelsey kendra kerri kiara
    kimberly kirsten krista kristen kristi kristie kristin kristina kristine kristy krystal kylie lacey latasha
    latoya laura lauren laurie leah linda lindsay lindsey lisa loretta lori lorraine lucia lucy lydia lynn
    mackenzie madeline madison makayla mallory mandy marcia margaret maria mariah marie marilyn marisa marissa
    martha mary maureen mckenzie meagan megan meghan melanie melinda melissa melody mercedes meredith mia michaela
    michele michelle mikayla mindy miranda misty molly monica monique nancy natalia natalie natasha nichole nicole
    nina norma olga olivia paige pam pamela patricia patty paula peggy penny phyllis priscilla rachael rachel
    raven rebecca rebekah regina renee rhonda rita roberta robyn rose ruth sabrina sally samantha sandra sandy
    sara sarah savannah selena shari sharon shawna sheena sheila shelby shelia shelley shelly sheri sherri sherry
    sheryl shirley sierra sofia sonia sonya sophia stacey stacie stacy stefanie stephanie sue summer susan suzanne
    sydney sylvia tabitha tamara tami tammie tammy tanya tara tasha teresa terri theresa tiffany tina toni tonya
    tracey traci tracie tricia valerie vanessa veronica vicki vickie victoria virginia wanda wendy whitney yesenia
    yolanda yvette yvonne zoe агата агафья акулина алевтина александра алена алина алиса алла аманда анастасия
    ангелина анжела анжелика анна антонина аня валентина валерия ванесса варвара василиса вера вероника виктория
    галина глафира дарья даша джессика евгения евдокия евпраксия евфросиния екатерина елена елизавета жанна
    зинаида зоя иванна ира ираида ирина ия карен катя кира клавдия ксения лариса лена лидия лиза лора лори лукия
    лусия любовь людмила люсия майя маргарита марина мария марфа маша милица мишель мия мэри надежда наина настя
    наталья наташа нина нинель нонна оксана октябрина олимпиада ольга оля патриция пелагея полина прасковья раиса
    регина рейчел сара светлана синклитикия софия софья таисия тамара татьяна ульяна фаина феврония фекла элеонора
    элли эмили эмилия юлия юля
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
