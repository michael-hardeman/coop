with Sparrow; use Sparrow;

package Coop_Secrets is

   MAX_NAME  : constant := 64;
   MAX_VALUE : constant := 65_536;

   type Secret is record
         Name    : Str_Unbound;
         Updated : Str_Unbound;
         Used_By : Str_Unbound;
      end record;

   type Secret_List is array (Positive range <>) of Secret;

   function  Valid_Name (Name : Str) return Boolean;
   function  Exists     (Name : Str) return Boolean;
   function  List                    return Secret_List;
   procedure Store      (Name, Value : Str; Output : in out Buffer; Succeeded : in out Boolean);
   procedure Remove     (Name : Str;        Output : in out Buffer; Succeeded : in out Boolean);

end;
