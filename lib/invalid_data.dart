/// What can be wrong in a filter or a source typed by the user, or in a file to
/// import.
enum InvalidData {
  /// There is no name.
  nameMissing,

  /// There are no words to look for.
  keywordMissing,

  /// The word in the detail has no letters or digits.
  wordWithoutLetters,

  /// The address is not a whole HTTPS one.
  addressInvalid,

  /// The interval is under the minimum.
  intervalTooShort,

  /// The file is over 1 MB.
  fileTooLarge,

  /// The file is not JSON.
  fileNotJson,

  /// The file is JSON, but not of this app.
  fileWithoutFilters,

  /// The version of the file is missing or unsupported.
  versionUnsupported,

  /// The name in the detail is that of an earlier filter of the file.
  nameRepeated,

  /// A filter of the file is not a JSON object.
  notAnObject,

  /// The severity in the detail doesn't exist.
  severityUnknown,

  /// The field in the detail has something else than texts.
  fieldNotTexts,

  /// The field in the detail is missing or of the wrong type.
  fieldInvalid,

  /// The field in the detail doesn't exist.
  fieldUnknown,
}

/// Thrown when data from the user is not valid. It has no words for the user:
/// the screens write them, in the language of the phone.
class InvalidDataException implements Exception {
  /// Creates the exception for this [problem].
  const InvalidDataException(
    this.problem, {
    this.detail = '',
    this.filterNumber,
  });

  /// What is wrong.
  final InvalidData problem;

  /// The word, name or field it is about, or empty if [problem] needs none.
  final String detail;

  /// Which filter of a file it is in, from 1, or null if none.
  final int? filterNumber;
}
