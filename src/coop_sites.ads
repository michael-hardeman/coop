with Sparrow; use Sparrow;

package Coop_Sites is

   MAX_SITES : constant := 128;
   MAX_LABEL : constant := 63;

   type Site is record
         Name : Str_Unbound;
         Port : Natural := 0;
      end record;

   type Site_List is array (Positive range <>) of Site;

   function  Domain           return Str;
   function  DNS_Address      return Str;
   function  Address_Of       (Name : Str) return Str;
   function  Valid_Name       (Name : Str) return Boolean;
   function  Valid_Port       (Port : Long) return Boolean;
   function  List             return Site_List;
   function  Root_Certificate return Str;
   function  Proxy_Running    return Boolean;
   procedure Set    (Name : Str; Port : Natural; Output : in out Buffer; Succeeded : in out Boolean);
   procedure Remove (Name : Str;                 Output : in out Buffer; Succeeded : in out Boolean);
   procedure Apply  (Output : in out Buffer; Succeeded : in out Boolean);

end;
