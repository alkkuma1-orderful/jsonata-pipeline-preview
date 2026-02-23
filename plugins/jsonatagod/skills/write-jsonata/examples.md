# Example Complete Testing and Fixing JSONata Workflow

```bash
# Step 0: Read the 850 sample to understand input structure and qualifiers
# cat data/guideline-sets/850_from_orgill_orgillinc_v1.0/850_sample.edi

# Iteration 1: Initial test
./testTransformation.sh \
  -g 110503 -i 109909 \
  -e ./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata

# Output JSON shows summary:
#   "accuracyScore": 90.48, "successBlueprints": 0, "failedBlueprints": 8, "validationErrors": 42

# Errors found:
# - "AP" is not a valid input (acknowledgmentTypeCode)
# - "CO" is not a valid input (referenceIdentificationQualifier)
# - text: must be array
# - unitPrice: Element is mandatory

# Fix 1: Check guidelines for valid acknowledgmentTypeCode values (use EDI path)
./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
  -g 110503 \
  -f BAK02

# Response shows allowed codes: AC, AD, AK, RD, RJ
# Update JSONata to map correct codes based on status

# Fix 2: Check REF qualifier - only "IA" allowed
# Fix 3: Wrap text segment in array using $append([], value)
# Fix 4: Add unitPrice mapping from input or 850 context

# Iteration 2: Test again
./testTransformation.sh \
  -g 110503 -i 109909 \
  -e ./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata

# Output JSON shows summary:
#   "accuracyScore": 98.81, "successBlueprints": 7, "failedBlueprints": 1, "validationErrors": 1

# Progress! Errors reduced from 42 to 1.
# Continue fixing remaining errors...

# ... repeat until validationErrors: 0, accuracyScore: 100%
```
