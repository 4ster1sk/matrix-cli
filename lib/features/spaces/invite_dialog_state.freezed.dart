// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'invite_dialog_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$InviteSearchState {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchState);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'InviteSearchState()';
}


}

/// @nodoc
class $InviteSearchStateCopyWith<$Res>  {
$InviteSearchStateCopyWith(InviteSearchState _, $Res Function(InviteSearchState) __);
}


/// Adds pattern-matching-related methods to [InviteSearchState].
extension InviteSearchStatePatterns on InviteSearchState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( InviteSearchIdle value)?  idle,TResult Function( InviteSearchLoading value)?  loading,TResult Function( InviteSearchResults value)?  results,TResult Function( InviteSearchUnavailable value)?  unavailable,TResult Function( InviteSearchFailed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case InviteSearchIdle() when idle != null:
return idle(_that);case InviteSearchLoading() when loading != null:
return loading(_that);case InviteSearchResults() when results != null:
return results(_that);case InviteSearchUnavailable() when unavailable != null:
return unavailable(_that);case InviteSearchFailed() when failed != null:
return failed(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( InviteSearchIdle value)  idle,required TResult Function( InviteSearchLoading value)  loading,required TResult Function( InviteSearchResults value)  results,required TResult Function( InviteSearchUnavailable value)  unavailable,required TResult Function( InviteSearchFailed value)  failed,}){
final _that = this;
switch (_that) {
case InviteSearchIdle():
return idle(_that);case InviteSearchLoading():
return loading(_that);case InviteSearchResults():
return results(_that);case InviteSearchUnavailable():
return unavailable(_that);case InviteSearchFailed():
return failed(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( InviteSearchIdle value)?  idle,TResult? Function( InviteSearchLoading value)?  loading,TResult? Function( InviteSearchResults value)?  results,TResult? Function( InviteSearchUnavailable value)?  unavailable,TResult? Function( InviteSearchFailed value)?  failed,}){
final _that = this;
switch (_that) {
case InviteSearchIdle() when idle != null:
return idle(_that);case InviteSearchLoading() when loading != null:
return loading(_that);case InviteSearchResults() when results != null:
return results(_that);case InviteSearchUnavailable() when unavailable != null:
return unavailable(_that);case InviteSearchFailed() when failed != null:
return failed(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function()?  loading,TResult Function( List<Profile> results,  bool limited)?  results,TResult Function()?  unavailable,TResult Function( InviteFailure failure)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case InviteSearchIdle() when idle != null:
return idle();case InviteSearchLoading() when loading != null:
return loading();case InviteSearchResults() when results != null:
return results(_that.results,_that.limited);case InviteSearchUnavailable() when unavailable != null:
return unavailable();case InviteSearchFailed() when failed != null:
return failed(_that.failure);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function()  loading,required TResult Function( List<Profile> results,  bool limited)  results,required TResult Function()  unavailable,required TResult Function( InviteFailure failure)  failed,}) {final _that = this;
switch (_that) {
case InviteSearchIdle():
return idle();case InviteSearchLoading():
return loading();case InviteSearchResults():
return results(_that.results,_that.limited);case InviteSearchUnavailable():
return unavailable();case InviteSearchFailed():
return failed(_that.failure);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function()?  loading,TResult? Function( List<Profile> results,  bool limited)?  results,TResult? Function()?  unavailable,TResult? Function( InviteFailure failure)?  failed,}) {final _that = this;
switch (_that) {
case InviteSearchIdle() when idle != null:
return idle();case InviteSearchLoading() when loading != null:
return loading();case InviteSearchResults() when results != null:
return results(_that.results,_that.limited);case InviteSearchUnavailable() when unavailable != null:
return unavailable();case InviteSearchFailed() when failed != null:
return failed(_that.failure);case _:
  return null;

}
}

}

/// @nodoc


class InviteSearchIdle implements InviteSearchState {
  const InviteSearchIdle();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchIdle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'InviteSearchState.idle()';
}


}




/// @nodoc


class InviteSearchLoading implements InviteSearchState {
  const InviteSearchLoading();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchLoading);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'InviteSearchState.loading()';
}


}




/// @nodoc


class InviteSearchResults implements InviteSearchState {
  const InviteSearchResults( List<Profile> results, {required this.limited}): _results = results;
  

 final  List<Profile> _results;
 List<Profile> get results {
  if (_results is EqualUnmodifiableListView) return _results;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_results);
}

 final  bool limited;

/// Create a copy of InviteSearchState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InviteSearchResultsCopyWith<InviteSearchResults> get copyWith => _$InviteSearchResultsCopyWithImpl<InviteSearchResults>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchResults&&const DeepCollectionEquality().equals(other.results, _results)&&(identical(other.limited, limited) || other.limited == limited));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_results),limited);
}

@override
String toString() {
    return 'InviteSearchState.results(results: $results, limited: $limited)';
}


}

/// @nodoc
abstract mixin class $InviteSearchResultsCopyWith<$Res> implements $InviteSearchStateCopyWith<$Res> {
  factory $InviteSearchResultsCopyWith(InviteSearchResults value, $Res Function(InviteSearchResults) _then) = _$InviteSearchResultsCopyWithImpl;
@useResult
$Res call({
 List<Profile> results, bool limited
});




}
/// @nodoc
class _$InviteSearchResultsCopyWithImpl<$Res>
    implements $InviteSearchResultsCopyWith<$Res> {
  _$InviteSearchResultsCopyWithImpl(this._self, this._then);

  final InviteSearchResults _self;
  final $Res Function(InviteSearchResults) _then;

/// Create a copy of InviteSearchState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? results = null,Object? limited = null,}) {
  return _then(InviteSearchResults(
null == results ? _self._results : results // ignore: cast_nullable_to_non_nullable
as List<Profile>,limited: null == limited ? _self.limited : limited // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class InviteSearchUnavailable implements InviteSearchState {
  const InviteSearchUnavailable();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchUnavailable);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'InviteSearchState.unavailable()';
}


}




/// @nodoc


class InviteSearchFailed implements InviteSearchState {
  const InviteSearchFailed(this.failure);
  

 final  InviteFailure failure;

/// Create a copy of InviteSearchState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InviteSearchFailedCopyWith<InviteSearchFailed> get copyWith => _$InviteSearchFailedCopyWithImpl<InviteSearchFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteSearchFailed&&(identical(other.failure, failure) || other.failure == failure));
}


@override
int get hashCode {
    return Object.hash(runtimeType,failure);
}

@override
String toString() {
    return 'InviteSearchState.failed(failure: $failure)';
}


}

/// @nodoc
abstract mixin class $InviteSearchFailedCopyWith<$Res> implements $InviteSearchStateCopyWith<$Res> {
  factory $InviteSearchFailedCopyWith(InviteSearchFailed value, $Res Function(InviteSearchFailed) _then) = _$InviteSearchFailedCopyWithImpl;
@useResult
$Res call({
 InviteFailure failure
});




}
/// @nodoc
class _$InviteSearchFailedCopyWithImpl<$Res>
    implements $InviteSearchFailedCopyWith<$Res> {
  _$InviteSearchFailedCopyWithImpl(this._self, this._then);

  final InviteSearchFailed _self;
  final $Res Function(InviteSearchFailed) _then;

/// Create a copy of InviteSearchState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? failure = null,}) {
  return _then(InviteSearchFailed(
null == failure ? _self.failure : failure // ignore: cast_nullable_to_non_nullable
as InviteFailure,
  ));
}


}

/// @nodoc
mixin _$InviteDialogState {


/// Create a copy of InviteDialogState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$InviteDialogStateCopyWith<InviteDialogState> get copyWith => _$InviteDialogStateCopyWithImpl<InviteDialogState>(this as InviteDialogState, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as InviteDialogState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is InviteDialogState&&(identical(other.query, _this.query) || other.query == _this.query)&&(identical(other.search, _this.search) || other.search == _this.search)&&const DeepCollectionEquality().equals(other.inviting, _this.inviting)&&const DeepCollectionEquality().equals(other.invited, _this.invited)&&(identical(other.inputFailure, _this.inputFailure) || other.inputFailure == _this.inputFailure)&&(identical(other.inputFailureDetail, _this.inputFailureDetail) || other.inputFailureDetail == _this.inputFailureDetail)&&const DeepCollectionEquality().equals(other.manualFailuresByUserId, _this.manualFailuresByUserId)&&const DeepCollectionEquality().equals(other.manualFailureDetailsByUserId, _this.manualFailureDetailsByUserId)&&const DeepCollectionEquality().equals(other.failuresByUserId, _this.failuresByUserId)&&const DeepCollectionEquality().equals(other.failureDetailsByUserId, _this.failureDetailsByUserId));
}


@override
int get hashCode {
  final _this = this as InviteDialogState;
  return Object.hash(runtimeType,_this.query,_this.search,const DeepCollectionEquality().hash(_this.inviting),const DeepCollectionEquality().hash(_this.invited),_this.inputFailure,_this.inputFailureDetail,const DeepCollectionEquality().hash(_this.manualFailuresByUserId),const DeepCollectionEquality().hash(_this.manualFailureDetailsByUserId),const DeepCollectionEquality().hash(_this.failuresByUserId),const DeepCollectionEquality().hash(_this.failureDetailsByUserId));
}

@override
String toString() {
  final _this = this as InviteDialogState;
  return 'InviteDialogState(query: ${_this.query}, search: ${_this.search}, inviting: ${_this.inviting}, invited: ${_this.invited}, inputFailure: ${_this.inputFailure}, inputFailureDetail: ${_this.inputFailureDetail}, manualFailuresByUserId: ${_this.manualFailuresByUserId}, manualFailureDetailsByUserId: ${_this.manualFailureDetailsByUserId}, failuresByUserId: ${_this.failuresByUserId}, failureDetailsByUserId: ${_this.failureDetailsByUserId})';
}


}

/// @nodoc
abstract mixin class $InviteDialogStateCopyWith<$Res>  {
  factory $InviteDialogStateCopyWith(InviteDialogState value, $Res Function(InviteDialogState) _then) = _$InviteDialogStateCopyWithImpl;
@useResult
$Res call({
 InviteSearchState search, String query, Set<String> inviting, Set<String> invited, InviteFailure? inputFailure, String? inputFailureDetail, Map<String, InviteFailure> manualFailuresByUserId, Map<String, String> manualFailureDetailsByUserId, Map<String, InviteFailure> failuresByUserId, Map<String, String> failureDetailsByUserId
});


$InviteSearchStateCopyWith<$Res> get search;

}
/// @nodoc
class _$InviteDialogStateCopyWithImpl<$Res>
    implements $InviteDialogStateCopyWith<$Res> {
  _$InviteDialogStateCopyWithImpl(this._self, this._then);

  final InviteDialogState _self;
  final $Res Function(InviteDialogState) _then;

/// Create a copy of InviteDialogState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? search = null,Object? query = null,Object? inviting = null,Object? invited = null,Object? inputFailure = freezed,Object? inputFailureDetail = freezed,Object? manualFailuresByUserId = null,Object? manualFailureDetailsByUserId = null,Object? failuresByUserId = null,Object? failureDetailsByUserId = null,}) {
  return _then(InviteDialogState(
search: null == search ? _self.search : search // ignore: cast_nullable_to_non_nullable
as InviteSearchState,query: null == query ? _self.query : query // ignore: cast_nullable_to_non_nullable
as String,inviting: null == inviting ? _self.inviting : inviting // ignore: cast_nullable_to_non_nullable
as Set<String>,invited: null == invited ? _self.invited : invited // ignore: cast_nullable_to_non_nullable
as Set<String>,inputFailure: freezed == inputFailure ? _self.inputFailure : inputFailure // ignore: cast_nullable_to_non_nullable
as InviteFailure?,inputFailureDetail: freezed == inputFailureDetail ? _self.inputFailureDetail : inputFailureDetail // ignore: cast_nullable_to_non_nullable
as String?,manualFailuresByUserId: null == manualFailuresByUserId ? _self.manualFailuresByUserId : manualFailuresByUserId // ignore: cast_nullable_to_non_nullable
as Map<String, InviteFailure>,manualFailureDetailsByUserId: null == manualFailureDetailsByUserId ? _self.manualFailureDetailsByUserId : manualFailureDetailsByUserId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,failuresByUserId: null == failuresByUserId ? _self.failuresByUserId : failuresByUserId // ignore: cast_nullable_to_non_nullable
as Map<String, InviteFailure>,failureDetailsByUserId: null == failureDetailsByUserId ? _self.failureDetailsByUserId : failureDetailsByUserId // ignore: cast_nullable_to_non_nullable
as Map<String, String>,
  ));
}
/// Create a copy of InviteDialogState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$InviteSearchStateCopyWith<$Res> get search {
  
  return $InviteSearchStateCopyWith<$Res>(_self.search, (value) {
    return _then(_self.copyWith(search: value));
  });
}
}


/// Adds pattern-matching-related methods to [InviteDialogState].
extension InviteDialogStatePatterns on InviteDialogState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({required TResult orElse(),}){
final _that = this;
switch (_that) {
case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(){
final _that = this;
switch (_that) {
case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({required TResult orElse(),}) {final _that = this;
switch (_that) {
case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>() {final _that = this;
switch (_that) {
case _:
  return null;

}
}

}

// dart format on
