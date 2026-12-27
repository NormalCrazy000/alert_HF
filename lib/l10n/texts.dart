import '../alerts/alert.dart';
import '../alerts/checker.dart';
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

  /// The name of [state].
  String state(AlertState state) => switch (state) {
    AlertState.unseen => stateNew,
    AlertState.seen => stateSeen,
    AlertState.resolved => stateResolved,
  };

  /// How a check asked by the user went. The [result] is null if it broke.
  String checkResult(CheckResult? result) => switch (result) {
    null => unexpectedError,
    (offline: true, checked: _, failed: _, found: _, changed: _) => noNetwork,
    (checked: 0, offline: _, failed: _, found: _, changed: _) => nothingToCheck,
    (failed: 0, offline: _, checked: _, :final found, :final changed) =>
      checkDone(found, changed),
    (:final failed, offline: _, checked: _, :final found, :final changed) =>
      '${checkDone(found, changed)} ${failingSources(failed)}',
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
    SourceProblem.otherSite => sourceOtherSite(e.detail),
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
