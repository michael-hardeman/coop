with Sparrow; use Sparrow;

package Coop_Policy is

   function Protected_Unit  (File_Name : Str)                     return Boolean;
   function Unit_Refusal    (File_Name, Content, Original : Str; Broken, Update : Boolean := False) return Str;
   function Control_Refusal (Action, File_Name : Str; Broken : Boolean := False)             return Str;
   function Changes         (Original, Content : Str)             return Str;

end;
