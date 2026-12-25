with Sparrow; use Sparrow;

package Coop_Images is

   MAX_REFERENCE : constant := 255;
   MAX_TAGS      : constant := 150;
   DOC_LIMIT     : constant := 12_000;
   SEARCH_LIMIT  : constant := 12;
   WAIT_SECONDS  : constant := 30;

   function Valid_Reference (Reference : Str) return Boolean;
   function Valid_Query     (Query : Str)     return Boolean;
   function Is_Digest       (Text : Str)      return Boolean;

   function Repository_Of (Reference : Str) return Str;
   function Tagged        (Reference : Str) return Str;

   procedure Look_Up (Reference : Str; Digest, Version : in out Str_Unbound; Found : in out Boolean);

   function Search  (Query : Str)                     return Str;
   function Tags    (Reference : Str; Filter : Str)   return Str;
   function Inspect (Reference : Str)                 return Str;
   function Docs    (Reference : Str; Topic : Str)    return Str;

end;
