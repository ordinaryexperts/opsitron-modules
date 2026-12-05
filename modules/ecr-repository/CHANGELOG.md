# Changelog

All notable changes to this module are documented in this file.

## [1.1.1] - 2026-12-04

### Fixed
- Require AWS provider `>= 6.8.0`. The `image_tag_mutability_exclusion_filter` block used since 1.1.0 needs it; with an older provider the plan failed with "Unsupported block type" instead of a version error

## [1.1.0] - 2026-02-25

### Added
- Immutable tag exclusions for mutable tags like `latest`
- Explicit account ID in ECR repository policy

## [1.0.0] - 2026-02-18

### Added
- Initial ECR repository module with lifecycle policies and cross-account access
