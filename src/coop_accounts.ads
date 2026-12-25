with Sparrow;      use Sparrow;
with Sparrow.Http; use Sparrow.Http;

package Coop_Accounts is

   MIN_PASSWORD : constant := 8;
   MAX_PASSWORD : constant := 200;

   procedure Open_Connection  (Worker : Worker_Id);
   procedure Close_Connection (Worker : Worker_Id);

   function  Any_Accounts (Worker : Worker_Id) return Boolean;
   function  Stamp_Of     (Worker : Worker_Id; Id : Long) return Natural;
   procedure Check        (Worker   : Worker_Id;
                           Name     : Str_UTF8;
                           Password : Str;
                           Id       : in out Long;
                           Stamp    : in out Natural;
                           Found    : in out Str_Unbound);

   function  Change_Asked return Boolean;
   procedure Change_From_Environment;

end;
