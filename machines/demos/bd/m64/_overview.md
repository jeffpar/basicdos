
### BASIC Samples

{% if include.hw == "xt" %}The hard disk's **BD\\SAMPLES** directory contains text copies of the BASIC samples from the IBM PC DOS 1.00 diskette (eg, DONKEY.BAS), but most of them use graphics{% else %}DONKEY.BAS, the BASIC game from the IBM PC DOS 1.00 diskette, uses graphics{% endif %}, so try the [Color Graphics](../../s80/{{ include.hw }}/) machine demo instead.

### **CONFIG.BD** from the BASIC-DOS {% if include.hw == "xt" %}HD Real Mode{% else %}Monochrome{% endif %} Demo Diskette

```
{% if include.hw == "xt" %}{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-REAL"] }}{% else %}{% include_relative CONFIG.BD %}{% endif %}
```
{% include listings.html %}
