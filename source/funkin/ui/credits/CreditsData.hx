package funkin.ui.credits;

/**
 * The members of the Funkin' Crew, organized by their roles.
 */
typedef CreditsData =
{
  var entries:Array<CreditsDataRole>;
}

/**
 * The members of a specific role on the Funkin' Crew.
 */
typedef CreditsDataRole =
{
  @:optional
  var header:String;
  @:optional @:default([])
  var body:Array<CreditsDataMember>;
  @:optional @:default(false)
  var appendBackers:Bool;
}

/**
 * A member of a specific person on the Funkin' Crew.
 *
 * Optional fields follow Psych Engine's credits format:
 * a description shown in the bottom bar, a link opened on accept,
 * an icon from `images/credits`, and a background tint color.
 */
typedef CreditsDataMember =
{
  var line:String;
  @:optional
  var description:String;
  @:optional
  var link:String;
  @:optional
  var icon:String;
  @:optional
  var color:String;
  @:optional @:default(true)
  var selectable:Bool;
}
