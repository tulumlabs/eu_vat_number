# EuVatNumber

Offline validation of the VAT numbers of the 27 EU member states by format
and check digit. For Spain it accepts every form of NIF, the number a Spanish
VAT number carries after `ES`, and tells a natural person's NIF from an
entity's. It never calls VIES or a tax authority, so a valid number is well
formed, not necessarily issued.

```elixir
EuVatNumber.valid?(:ES, "B12345674")         # entity (CIF)
EuVatNumber.valid?(:ES, "K1234567L")         # Spaniard under 14 without a DNI
EuVatNumber.valid?(:EL, "094429812")         # Greece uses its VIES code, EL
EuVatNumber.es_natural_person?("X1234567L")  # NIE
EuVatNumber.supported_codes()
```

Numbers are bare: no country prefix, no spaces or separators, capital letters.
The code is the VIES prefix as an atom, which matches ISO 3166 except Greece
(`:EL`, not `:GR`).

## Countries

Each country has a section with its rules, notes and sources, under the
heading of its name and VIES code. A country without a section yet cites its
sources next to its algorithm in
[lib/eu_vat_number.ex](https://github.com/tulumlabs/eu_vat_number/blob/main/lib/eu_vat_number.ex);
most of those are ports of [valvat](https://github.com/yolk/valvat) (MIT).

### Spain (ES)

#### Rules

`valid?(:ES, number)` accepts every form of NIF below.
`es_natural_person?/1` accepts the forms of a natural person.

| Form | Shape | Check character | Natural person |
| --- | --- | --- | --- |
| DNI | 8 digits + letter | DNI letter of the 8 digits mod 23 | yes |
| NIE | X, Y or Z + 7 digits + letter | DNI letter, with X, Y, Z weighing 0, 1, 2 | yes |
| NIF K, L, M | K, L or M + 7 digits + letter | DNI letter of the 7 digits | yes |
| Entity (CIF) | A–H, J, N, P–S, U, V or W + 7 digits + control | Digit or letter from the Luhn sum of the 7 digits | no |

#### Notes

K is for Spaniards under 14 living in Spain without a DNI, L for Spaniards
living abroad, and M for foreigners without a NIE. All three are NIFs of
natural persons, and their letter is a DNI's, computed over the seven digits
after the initial letter, which adds no weight.

#### Sources

- AEAT (Agencia Tributaria), [Composición del NIF: personas físicas](https://sede.agenciatributaria.gob.es/Sede/ayuda/manuales-videos-folletos/manuales-practicos/guia-practica-cumplimentacion-modelo-censal-036/anexos/anexo-01-solicitud-nif-documentacion-aportar/informacion-sobre-numero-identificacion-fiscal/composicion-nif/personas-fisicas.html):
  the forms of a natural person's NIF (DNI, NIE, K, L, M) and who assigns each.
- AEAT (Agencia Tributaria), [Composición del NIF: personas jurídicas y entidades](https://sede.agenciatributaria.gob.es/Sede/ayuda/manuales-videos-folletos/manuales-practicos/guia-practica-cumplimentacion-modelo-censal-036/anexos/anexo-01-solicitud-nif-documentacion-aportar/informacion-sobre-numero-identificacion-fiscal/composicion-nif/personas-juridicas-entidades.html):
  the initial letters of an entity's NIF.
- AEAT, D.I.T. Subdirección General de Aplicaciones, [Número de Identificación Fiscal (N.I.F.)](https://www.caib.es/sites/civitasmanualsisuport/f/41519),
  2008, an AEAT note hosted by the Government of the Balearic Islands: the
  check algorithm "es exactamente el mismo para todas las configuraciones de
  NIFs de personas físicas" and runs over "los 8 dígitos del DNI o los siete
  dígitos siguientes a la letra inicial en el resto de los casos"; only a
  NIE's X, Y and Z add a weight (0, 1, 2). It also gives which entities take a
  digit and which a letter as control character.
- [Real Decreto 1065/2007](https://www.boe.es/buscar/act.php?id=BOE-A-2007-15984),
  articles 19 to 22, and [Orden EHA/451/2008](https://www.boe.es/buscar/act.php?id=BOE-A-2008-3580):
  the legal composition of each form.
- The European Commission's [TIN online check](https://ec.europa.eu/taxation_customs/tin/#/check-tin),
  which applies the algorithm Spain reports, agrees with this package on
  every Spanish natural person's NIF in the tests, K, L and M included. It
  uppercases its input first; this package takes capitals only.
