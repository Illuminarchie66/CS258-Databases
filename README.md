# CS258 Databases
This was my year 2 databases coursework! The idea behind this was to introduce a database system with SQL, linking it with Java, so that we can perform different operations effeciently. It was using the premise of a gig/concert management system. We had a PostgreSQL database backend, and a Java frontend using JDBC to interface with it. We managed acts, venues, gigs, tickets and customers; and we had 8 tasks which were referred to as *options*. These were different ways for the user to interact with the database via a command-line menu. We were to implement these options, as well as improving the design of the database. 

## How to run
Since this required data and setup from the university machines, we don't have exact mechanisms or data to run this. The general process would be: 

### Prerequisites
Make sure you have the following installed:
- PostgreSQL
- Java JDK
- PostgreSQL JDBC driver jar
- If using socket connection: junixsocket library jar

### Database setup
1. Create the database:
```
createdb cwk
```
2. Connect to it:
```
psql cwk
```
3. Run the schema file to create all tables, views, functions and triggers:
```
psql -d cwk -f schema.sql
```
4. If you have a data file, populate it:
```
psql -d cwk -f data.sql
```

### Connection method
The default `getSocketConnection()` is configured for the original university environment and will likely not work locally. Switch to `getPortConnection()` instead by changing this line in main():
```
Connection conn = getSocketConnection();
```
to
```
Connection conn = getPortConnection();
```
Then verify these match your local PostgreSQL setup in `getPortConnection()`:
```
String user = "postgres";
String passwrd = "password";
// and the database name in the URL:
"jdbc:postgresql://127.0.0.1:5432/cwk?user="+ user +"&password=" + passwrd
```

### Compiling and Running
1. Place `GigSystem.java` and the JDBC jar in the same directory
2. Compile:
```
javac -cp .:postgresql-42.x.x.jar GigSystem.java
```
3. Run:
```
java -cp .:postgresql-42.x.x.jar GigSystem
```
This will give you a command line interface you will be able to use to select each of the options. 