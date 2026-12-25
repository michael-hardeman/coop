with Sparrow;      use Sparrow;
with Sparrow.Json; use Sparrow.Json;

package Coop_Json is

   type Tree is access Document;

   function  Parse  (Source : Str) return Tree;
   procedure Free   (This : in out Tree);
   function  Field  (Source : Str; Name : Str_UTF8) return Str;
   function  Number (Source : Str; Name : Str_UTF8) return Long;

end;
