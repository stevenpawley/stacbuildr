# Create Standard WorldView-3 Bands

Helper function to create standard band definitions for WorldView-3
sensors. Bands outside the EO common-name spectral ranges retain their
provider band name and wavelengths but omit `common_name`.

## Usage

``` r
worldview3_bands()
```

## Value

A list of EO band objects representing WorldView-3 bands.

## Examples

``` r
bands <- worldview3_bands()
```
