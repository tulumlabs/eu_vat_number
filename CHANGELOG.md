# Changelog

## 0.2.0 (unreleased)

### Added

- `generate/2` gives a valid number for a country, random or by `:index`. For
  a given country and options, each index in `0..space_size - 1` maps to
  exactly one valid number, in the order the country documents.
- `space_size/2` gives the number of indexes for a country and options.
- `generatable_codes/0` lists the countries `generate/2` supports.
- Spain (`:ES`) generates every form of NIF: `type: :dni`, `:nie`,
  `:natural` (DNI, NIE, K, L, M) and `:entity` (CIF), with `:letter` for NIEs
  and entities.

## 0.1.0 (2026-12-14)

### Added

- `valid?/2` validates the VAT numbers of the 27 EU member states offline, by
  format and check digit, and every form of Spanish NIF.
- `es_natural_person?/1` tells a Spanish natural person's NIF from an entity's.
- `supported_codes/0` lists the 27 VIES codes.
