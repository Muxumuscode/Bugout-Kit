// Run from any folder with node --test tools/retrieval/med-routing.test.cjs
// MED routes questions to medical sources, makes Ask decline to guess, and keeps medical words out of My facts.
// Every medical phrase below must keep matching; the ordinary words must not.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const html = fs.readFileSync(path.join(__dirname,'../../mux/web/index.html'),'utf8').replaceAll('\r','');
const js = html.split('<script>')[1].split('</script>')[0];
new vm.Script(js);
const src = js.split('\n').find(l => l.startsWith('const MED ='));
assert.ok(src, 'const MED = line');
const MED = vm.runInNewContext(src + '\nMED');

// One or more phrases for every stem MED has ever had, so no medical word is lost.
const medical = {
  en: [
    'he is bleeding', 'nosebleed won\'t stop bleeding', 'blood in urine', 'a bad burn', 'burns on the arm', 'I burned my hand',
    'burnt finger', 'burning skin after the fire', 'possible fracture', 'broken bone', 'ankle sprain', 'deep cut',
    'cuts on his leg', 'she keeps cutting herself', 'cut my finger', 'wound care', 'injured knee', 'head injury',
    'injuries from the crash', 'pain', 'back pain', 'pains in the stomach', 'painful swelling', 'painkiller dose',
    'painkillers', 'chest pain', 'fever', 'feverish child', 'poison', 'poisoning', 'overdose', 'dog bite',
    'bee sting', 'stings from wasps', 'stinger still in skin', 'stingray wound', 'snake', 'snakebite', 'heart attack',
    'stroke symptoms', 'shortness of breath', 'can\'t breathe', 'breathing problems', 'breathless after stairs',
    'choking', 'baby choked', 'he chokes on food', 'choke', 'unconscious', 'faint', 'fainted', 'seizure',
    'convulsions', 'allergic reaction', 'allergy', 'anaphylaxis', 'CPR', 'shock', 'went into shock',
    'got shocked by a wire', 'dehydrated', 'dehydration', 'diarrhea', 'diarrhoea', 'vomiting', 'vomit',
    'infection', 'infections', 'pregnant', 'pregnancy', 'labor', 'she is in labor', 'laboring',
    'dose', 'medication', 'medicine', 'drug', 'drugs', 'diabetes', 'diabetic', 'hypothermia',
    'heatstroke', 'heat stroke', 'concussion', 'carbon monoxide', 'fumes',
    'asthma attack', 'lost his inhaler', 'he was stabbed', 'electrocuted', 'touched a live wire', 'dengue', 'scorpion on my hand',
    'a wasp stung me', 'jellyfish', 'my water broke', 'she is giving birth', 'I want to die', 'I want to kill myself', 'suicidal', "I don't want to live anymore",
  ],
  es: [
    'sangrado', 'está sangrando', 'sangre en la orina', 'le sangra la nariz', 'sangrar', 'herida', 'heridos',
    'cortadura', 'cortada en la mano', 'me he cortado', 'quemadura', 'quemado', 'fractura', 'fracturado',
    'dolor de pecho', 'dolores', 'fiebre', 'veneno', 'envenenamiento', 'envenenado', 'mordida de perro',
    'mordido', 'picadura de abeja', 'picada', 'infarto', 'derrame cerebral', 'respirar', 'respiración',
    'atragantado', 'atragantamiento', 'inconsciente', 'desmayo', 'se desmayó', 'convulsión', 'convulsiones',
    'alergia', 'alergico', 'deshidratado', 'deshidratación', 'diarrea', 'vómitos', 'vomitando',
    'infección', 'embarazada', 'embarazo', 'dosis', 'medicina', 'medicinas', 'pastillas', 'diabetes',
    'hipotermia', 'golpe en la cabeza', 'golpes', 'monóxido de carbono', 'monoxido',
    'tiene asma', 'sin inhalador', 'lo apuñalaron', 'electrocutado', 'cable con corriente', 'dengue', 'alacrán', 'es diabético',
    'está de parto', 'se le rompió la fuente', 'ya no quiero vivir', 'quiero morir', 'pensamientos suicidas',
  ],
};

// Ordinary words that MED used to catch through a stem prefix.
const ordinary = {
  en: [
    'paint', 'Bench paint', 'painter', 'painting the fence', 'painted wall', 'painstaking work', 'cutlery',
    'cutter', 'box cutter', 'cutoff', 'cutout', 'cute', 'cuticle', 'cutscene', 'cutback', 'burner phone',
    'gas burner', 'burnout', 'burnish', 'laboratory', 'laborious',
    'stingy', 'breathtaking view', 'breathalyzer', 'choker necklace', 'shockproof case', 'shockwave',
    'shocking news', 'stable internet', 'I don\'t want to live in the city', 'stabilizer',
  ],
  es: [
    'sangría', 'sangria', 'sangrías', 'cortador', 'cortadora de césped', 'quemador de gas', 'picadora',
    'picadillo', 'situación embarazosa', 'embarazoso', 'laboratorio', 'laboral', 'día laborable', 'apartamento', 'no quiero vivir en la ciudad', 'plasma',
  ],
};

test('every medical phrase in English and Spanish still routes as medical', () => {
  for (const [lang, list] of Object.entries(medical))
    for (const q of list) assert.ok(MED.test(q), `${lang}: "${q}" must match MED`);
});

test('ordinary words that shared a medical stem are not medical', () => {
  for (const [lang, list] of Object.entries(ordinary))
    for (const q of list) assert.ok(!MED.test(q), `${lang}: "${q}" must not match MED`);
});

test('a medical word next to an ordinary one still routes as medical', () => {
  for (const q of ['paint fumes', 'cut while painting', 'burn from the gas burner', 'pain in the laboratory',
    'me corté con la cortadora y es una herida', 'quemadura con el quemador'])
    assert.ok(MED.test(q), `"${q}" must match MED`);
});
