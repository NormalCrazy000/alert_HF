import '../filters/filter.dart';
import '../invalid_data.dart';
import '../sources/news.dart';
import '../sources/source.dart';
import 'app_localizations.dart';

/// The words, in the language of the phone, for what the models only name.
extension Texts on AppLocalizations {
  /// The name of [severity].
  String severity(Severity severity) => switch (severity) {
    Severity.low => severityLow,
    Severity.medium => severityMedium,
    Severity.high => severityHigh,
    Severity.critical => severityCritical,
  };

  /// What is wrong in data typed by the user or in a file.
  String invalidData(InvalidDataException e) {
    final problem = switch (e.problem) {
      InvalidData.nameMissing => nameMissing,
      InvalidData.keywordMissing => keywordMissing,
      InvalidData.wordWithoutLetters => wordWithoutLetters(e.detail),
      InvalidData.addressInvalid => addressInvalid,
      InvalidData.intervalTooShort => intervalTooShort(minInterval),
      InvalidData.fileTooLarge => fileTooLarge,
      InvalidData.fileNotJson => fileNotJson,
      InvalidData.fileWithoutFilters => fileWithoutFilters,
      InvalidData.versionUnsupported => versionUnsupported,
      InvalidData.nameRepeated => nameRepeated(e.detail),
      InvalidData.notAnObject => notAnObject,
      InvalidData.severityUnknown => severityUnknown(e.detail),
      InvalidData.fieldNotTexts => fieldNotTexts(e.detail),
      InvalidData.fieldInvalid => fieldInvalid(e.detail),
      InvalidData.fieldUnknown => fieldUnknown(e.detail),
    };
    final number = e.filterNumber;
    return number == null ? problem : filterProblem(number, problem);
  }

  /// Why a source could not be read.
  String sourceError(SourceException e) => switch (e.problem) {
    SourceProblem.tooSlow => sourceTooSlow,
    SourceProblem.unreachable => sourceUnreachable,
    SourceProblem.notHttps => sourceNotHttps,
    SourceProblem.badRedirect => sourceBadRedirect,
    SourceProblem.localNetwork => sourceLocalNetwork,
    SourceProblem.tooManyRedirects => sourceTooManyRedirects,
    SourceProblem.httpError => sourceHttpError(e.detail),
    SourceProblem.wrongType => sourceWrongType(e.detail),
    SourceProblem.tooLarge => sourceTooLarge,
    SourceProblem.badFormat => sourceBadFormat,
    SourceProblem.notFeed => sourceNotFeed,
    SourceProblem.unreadable => sourceUnreadable,
    SourceProblem.parsingTooSlow => sourceParsingTooSlow,
  };
}
